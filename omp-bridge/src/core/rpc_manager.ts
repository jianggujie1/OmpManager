import { randomBytes } from "node:crypto";
import { readConfiguredModelRoles } from "./model_roles.ts";
import { findOmpBinary } from "../platform/paths.ts";
import { killProcessTree, spawnOmpRpc, type OmpRpcProcess } from "../platform/process.ts";
import type { SessionStatus } from "../types.ts";

const READY_TIMEOUT_MS = 20_000;
const COMMAND_TIMEOUT_MS = 15_000;
const PROMPT_TIMEOUT_MS = 45_000;
/** Release the session lease shortly after a turn settles so other omp processes
 * can write the same session file without being moved to a new sibling branch. */
const IDLE_CLOSE_MS = 2_000;

interface PendingCommand {
  resolve: (frame: Record<string, unknown>) => void;
  reject: (err: Error) => void;
  timer: ReturnType<typeof setTimeout>;
}

interface PendingUiQuestion {
  id: string;
  options: Array<{ label: string }>;
  multi?: boolean;
}

interface PendingUiRequest {
  id: string;
  method: string;
  options: string[];
  questions?: PendingUiQuestion[];
}

export interface ManagedSession {
  /** Logical session id used for bridge/WS events (may be an older branch id requested by clients). */
  sessionId: string;
  /** Real session id reported by the running omp process (changes if omp moves off a contested file). */
  ompSessionId: string;
  cwd: string;
  modelRole: string;
  status: SessionStatus;
  pendingApprovalCount: number;
  process: OmpRpcProcess;
  pendingCommands: Map<string, PendingCommand>;
  pendingUi: Map<string, PendingUiRequest>;
  nextCommandId: number;
  readyDone: boolean;
  resolveReady: () => void;
  rejectReady: (err: Error) => void;
  ready: Promise<void>;
  idleTimer?: ReturnType<typeof setTimeout>;
}

export type RpcEventSink = (sessionId: string, eventType: string, payload: Record<string, unknown>) => void;

export interface ModelRoleResult {
  role: string;
  provider: string;
  modelId: string;
  name: string | null;
}

interface ModelPickerRow {
  provider?: string;
  id?: string | null;
  name?: string;
  role?: string;
  roles?: Array<{ role?: string; label?: string }>;
  thinkingLevel?: string;
}

function rpcError(code: string, message: string): Error & { code: string } {
  return Object.assign(new Error(message), { code });
}

function truncate(value: string, max = 400): string {
  return value.length > max ? `${value.slice(0, max)}...` : value;
}

function stringifyPreview(value: unknown, max = 400): string {
  if (value === undefined || value === null) return "";
  try {
    return truncate(typeof value === "string" ? value : JSON.stringify(value), max);
  } catch {
    return "";
  }
}

export class RpcManager {
  private sessions = new Map<string, ManagedSession>();
  private starting = new Set<ManagedSession>();

  constructor(private readonly onEvent: RpcEventSink) {}

  getRuntimeStateMap() {
    const map = new Map<string, { status: SessionStatus; pendingApprovalCount: number; modelRole: string }>();
    for (const [id, s] of this.sessions.entries()) {
      map.set(id, {
        status: s.status,
        pendingApprovalCount: s.pendingApprovalCount,
        modelRole: s.modelRole,
      });
    }
    return map;
  }

  getActiveCount(): number {
    return this.sessions.size;
  }

  isRunning(sessionId: string): boolean {
    return this.sessions.has(sessionId);
  }

  /** Spawns a fresh `omp --mode rpc` process and binds it to the real omp session id. */
  async create(opts: {
    cwd: string;
    modelRole?: string;
    tools?: string[];
    initialPrompt?: string;
  }): Promise<{ sessionId: string; sessionFile: string | null }> {
    const managed = this.launch({ cwd: opts.cwd, modelRole: opts.modelRole, tools: opts.tools });
    try {
      await this.awaitReady(managed);
      const state = await this.fetchState(managed);
      const sessionId =
        typeof state.sessionId === "string" && state.sessionId
          ? state.sessionId
          : `sess_${randomBytes(6).toString("hex")}`;
      managed.ompSessionId = sessionId;
      this.bind(managed, sessionId);
      if (opts.modelRole && opts.modelRole !== "default") {
        await this.setModelRole(sessionId, opts.modelRole);
      }
      this.onEvent(sessionId, "session.updated", {});
      if (opts.initialPrompt && opts.initialPrompt.trim()) {
        await this.sendPrompt(sessionId, opts.initialPrompt);
      }
      return {
        sessionId,
        sessionFile: typeof state.sessionFile === "string" ? state.sessionFile : null,
      };
    } catch (err) {
      this.discard(managed);
      throw err;
    }
  }

  /**
   * Resumes a saved omp conversation by session file so phone prompts continue the real thread.
   * The process is bound to the caller's logical session id even when omp reports (or later
   * moves to) a different sibling id, so WS events stay attached to the client's subscription.
   */
  async resume(opts: {
    sessionId: string;
    sessionFile: string;
    cwd?: string;
    modelRole?: string;
  }): Promise<{ sessionId: string; resolvedSessionId: string; sessionFile: string | null }> {
    const existing = this.sessions.get(opts.sessionId);
    if (existing) {
      return {
        sessionId: existing.sessionId,
        resolvedSessionId: existing.ompSessionId || existing.sessionId,
        sessionFile: null,
      };
    }

    const managed = this.launch({
      sessionFile: opts.sessionFile,
      cwd: opts.cwd || process.cwd(),
      modelRole: opts.modelRole,
    });
    try {
      await this.awaitReady(managed);
      const state = await this.fetchState(managed);
      const actualId =
        typeof state.sessionId === "string" && state.sessionId ? state.sessionId : opts.sessionId;
      managed.ompSessionId = actualId;
      this.bind(managed, opts.sessionId);
      this.onEvent(opts.sessionId, "session.updated", {});
      return {
        sessionId: opts.sessionId,
        resolvedSessionId: actualId,
        sessionFile: typeof state.sessionFile === "string" ? state.sessionFile : opts.sessionFile,
      };
    } catch (err) {
      this.discard(managed);
      throw err;
    }
  }

  /** Switches the active omp process to the model configured for `role`. */
  async setModelRole(sessionId: string, role: string): Promise<ModelRoleResult> {
    const managed = this.requireSession(sessionId);
    const normalizedRole = role.trim();
    if (!normalizedRole) {
      throw rpcError("INVALID_PAYLOAD", "Model role is empty.");
    }
    const resolved = await this.resolveModelRole(managed, normalizedRole);
    const res = await this.sendCommand(managed, {
      type: "set_model",
      provider: resolved.provider,
      modelId: resolved.modelId,
      role: normalizedRole,
    });
    if (res.success !== true) {
      throw rpcError("OMP_RPC_ERROR", String(res.error ?? `set_model failed for role ${normalizedRole}`));
    }
    managed.modelRole = normalizedRole;
    this.emit(managed, "session.updated", {});
    if (managed.status === "idle") this.scheduleIdleClose(managed);
    return resolved;
  }

  async sendPrompt(sessionId: string, text: string): Promise<void> {
    const managed = this.requireSession(sessionId);
    if (managed.idleTimer) {
      clearTimeout(managed.idleTimer);
      managed.idleTimer = undefined;
    }
    managed.status = "running";
    this.onEvent(sessionId, "session.updated", {});
    const res = await this.sendCommand(managed, { type: "prompt", message: text }, PROMPT_TIMEOUT_MS);
    if (res.success !== true) {
      managed.status = managed.pendingApprovalCount > 0 ? "waiting_input" : "idle";
      this.onEvent(sessionId, "session.updated", {});
      throw rpcError("OMP_RPC_ERROR", String(res.error ?? "prompt failed"));
    }
  }

  abort(sessionId: string): void {
    const managed = this.requireSession(sessionId);
    managed.status = managed.pendingApprovalCount > 0 ? "waiting_input" : "idle";
    this.onEvent(sessionId, "session.updated", {});
    void this.sendCommand(managed, { type: "abort" }).catch((err) => {
      console.error(`[omp:${sessionId}] abort failed:`, err);
    });
  }

  respond(
    sessionId: string,
    payload: { requestId: string; decision?: string; selectedOptions?: string[]; text?: string },
  ): void {
    const managed = this.requireSession(sessionId);
    const ui = managed.pendingUi.get(payload.requestId);
    if (!ui) {
      throw rpcError("UI_REQUEST_NOT_FOUND", "No pending interaction for that requestId.");
    }

    const decision = payload.decision;
    const selected = payload.selectedOptions ?? [];
    const text = (payload.text ?? "").trim();
    let response: Record<string, unknown>;

    if (ui.method === "select") {
      if (decision === "deny") {
        response = { type: "extension_ui_response", id: ui.id, cancelled: true };
      } else {
        let value = selected.find((opt) => ui.options.includes(opt));
        if (!value && ui.options.length > 0) {
          // "Approve" button with no explicit option: pick an approval-ish option (never Deny).
          value =
            ui.options.find((opt) => /^approve|^allow|^yes\b/i.test(opt)) ??
            ui.options.find((opt) => !/deny|reject|cancel/i.test(opt)) ??
            ui.options[0];
        }
        response =
          value !== undefined
            ? { type: "extension_ui_response", id: ui.id, value }
            : { type: "extension_ui_response", id: ui.id, cancelled: true };
      }
    } else if (ui.method === "confirm") {
      response = { type: "extension_ui_response", id: ui.id, confirmed: decision !== "deny" };
    } else if (ui.method === "input" || ui.method === "editor") {
      response =
        decision === "deny"
          ? { type: "extension_ui_response", id: ui.id, cancelled: true }
          : { type: "extension_ui_response", id: ui.id, value: text || selected[0] || "" };
    } else if (ui.method === "ask") {
      const question = ui.questions?.[0];
      if (decision === "deny" || !question) {
        response = { type: "extension_ui_response", id: ui.id, cancelled: true };
      } else {
        const allowed = new Set(question.options.map((opt) => opt.label));
        let chosen = selected.filter((opt) => allowed.has(opt));
        if (question.multi !== true) chosen = chosen.slice(0, 1);
        let customInput: string | undefined = text || undefined;
        let finalSelected = chosen;
        if (question.multi !== true && customInput) {
          // A single-select answer cannot carry both an option and custom input.
          finalSelected = [];
        }
        if (finalSelected.length === 0 && !customInput) {
          response = { type: "extension_ui_response", id: ui.id, cancelled: true };
        } else {
          response = {
            type: "extension_ui_response",
            id: ui.id,
            answers: [
              {
                id: question.id,
                selectedOptions: finalSelected,
                ...(customInput ? { customInput } : {}),
              },
            ],
          };
        }
      }
    } else {
      response = { type: "extension_ui_response", id: ui.id, cancelled: true };
    }

    this.writeJsonLine(managed, response);
    managed.pendingUi.delete(ui.id);
    if (managed.pendingApprovalCount > 0) managed.pendingApprovalCount -= 1;
    if (managed.pendingApprovalCount === 0 && managed.status === "waiting_input") {
      managed.status = "running";
    }
    this.onEvent(sessionId, "session.updated", {});
  }

  async close(sessionId: string, force = false): Promise<void> {
    const managed = this.sessions.get(sessionId);
    if (!managed) return;
    if (managed.idleTimer) {
      clearTimeout(managed.idleTimer);
      managed.idleTimer = undefined;
    }
    this.sessions.delete(sessionId);
    this.rejectAllPending(managed, rpcError("SESSION_CLOSED", "Session closed."));
    await killProcessTree(managed.process.pid, force);
  }

  async shutdownAll(): Promise<void> {
    const ids = Array.from(this.sessions.keys());
    await Promise.all(ids.map((id) => this.close(id, true)));
    await Promise.all(Array.from(this.starting).map((managed) => killProcessTree(managed.process.pid, true)));
    this.starting.clear();
  }

  private launch(opts: {
    sessionFile?: string;
    cwd: string;
    modelRole?: string;
    tools?: string[];
  }): ManagedSession {
    const binary = findOmpBinary();
    if (!binary) {
      throw rpcError("OMP_BINARY_MISSING", "omp binary not found on host.");
    }
    const args = ["--mode", "rpc"];
    if (opts.sessionFile) args.push("--resume", opts.sessionFile);
    if (opts.tools && opts.tools.length > 0) {
      args.push("--tools", opts.tools.join(","));
    }

    const proc = spawnOmpRpc({ binary, cwd: opts.cwd, args });
    const { promise: ready, resolve: resolveReady, reject: rejectReady } = Promise.withResolvers<void>();
    ready.catch(() => {});

    const managed: ManagedSession = {
      sessionId: `starting_${randomBytes(6).toString("hex")}`,
      ompSessionId: "",
      cwd: opts.cwd,
      modelRole: opts.modelRole || "default",
      status: "idle",
      pendingApprovalCount: 0,
      process: proc,
      pendingCommands: new Map(),
      pendingUi: new Map(),
      nextCommandId: 0,
      readyDone: false,
      resolveReady,
      rejectReady,
      ready,
    };
    this.starting.add(managed);

    this.consumeStdout(managed);
    this.consumeStderr(managed);

    proc.exited.then((code) => {
      this.starting.delete(managed);
      this.rejectAllPending(managed, rpcError("OMP_RPC_EXITED", `omp rpc exited with code ${code}`));
      if (!managed.readyDone) {
        managed.readyDone = true;
        managed.rejectReady(rpcError("OMP_RPC_EXITED", `omp rpc exited with code ${code} before ready`));
      }
      const wasBound = this.sessions.get(managed.sessionId) === managed;
      if (wasBound) {
        this.sessions.delete(managed.sessionId);
        this.onEvent(managed.sessionId, "session.turn_completed", {
          entryId: null,
          finishReason: code === 0 ? "stop" : "error",
          error: code === 0 ? null : `omp rpc exited with code ${code}`,
        });
        this.onEvent(managed.sessionId, "session.updated", {});
      }
    });

    return managed;
  }

  private bind(managed: ManagedSession, sessionId: string): void {
    if (this.sessions.has(sessionId)) {
      throw rpcError("SESSION_ALREADY_RUNNING", `Session ${sessionId} is already running.`);
    }
    managed.sessionId = sessionId;
    this.sessions.set(sessionId, managed);
    this.starting.delete(managed);
  }

  private discard(managed: ManagedSession): void {
    this.starting.delete(managed);
    this.sessions.delete(managed.sessionId);
    this.rejectAllPending(managed, rpcError("SESSION_CLOSED", "Session startup failed."));
    void killProcessTree(managed.process.pid, true);
  }

  private rejectAllPending(managed: ManagedSession, err: Error): void {
    for (const [id, pending] of managed.pendingCommands.entries()) {
      clearTimeout(pending.timer);
      pending.reject(err);
      managed.pendingCommands.delete(id);
    }
  }

  private async queryModelPicker(managed: ManagedSession, query: string, limit: number): Promise<ModelPickerRow[]> {
    const res = await this.sendCommand(managed, { type: "get_model_picker", query, limit });
    if (res.success !== true) {
      throw rpcError("OMP_RPC_ERROR", String(res.error ?? "get_model_picker failed"));
    }
    const data = res.data && typeof res.data === "object" ? (res.data as Record<string, unknown>) : {};
    const rows = Array.isArray(data.rows) ? (data.rows as ModelPickerRow[]) : [];
    return rows;
  }

  private async resolveModelRole(managed: ManagedSession, role: string): Promise<ModelRoleResult> {
    // omp's own model picker knows about configured quick roles (default/smol/slow/...) and
    // auto-mapped roles (vision/plan/task/...). Ask it first so the mapping stays in sync
    // with the host's config.yml and model catalog.
    const quickRows = await this.queryModelPicker(managed, `@${role}`, 20);
    let row = quickRows.find((candidate) => candidate.role === role);
    if (!row || !row.provider || !row.id) {
      const allRows = await this.queryModelPicker(managed, "", 200);
      row = allRows.find((candidate) =>
        Array.isArray(candidate.roles) &&
        candidate.roles.some((entry) => entry.role === role || entry.label === role),
      );
    }

    if (row?.provider && row.id) {
      return {
        role,
        provider: row.provider,
        modelId: row.id,
        name: typeof row.name === "string" ? row.name : null,
      };
    }

    // Fallback to the configured `modelRoles` entry (`provider/model-id`).
    const configured = readConfiguredModelRoles().find((entry) => entry.role === role)?.model ?? "";
    const slash = configured.indexOf("/");
    if (slash > 0 && slash < configured.length - 1) {
      return {
        role,
        provider: configured.slice(0, slash),
        modelId: configured.slice(slash + 1),
        name: null,
      };
    }
    throw rpcError("MODEL_ROLE_NOT_CONFIGURED", `Model role "${role}" is not configured on this host.`);
  }

  private scheduleIdleClose(managed: ManagedSession): void {
    if (managed.idleTimer) clearTimeout(managed.idleTimer);
    managed.idleTimer = setTimeout(() => {
      managed.idleTimer = undefined;
      if (this.sessions.get(managed.sessionId) !== managed) return;
      if (managed.status !== "idle") return;
      if (managed.pendingUi.size > 0 || managed.pendingCommands.size > 0) return;
      void this.close(managed.sessionId);
    }, IDLE_CLOSE_MS);
  }

  private async awaitReady(managed: ManagedSession): Promise<void> {
    const timeout = Promise.withResolvers<never>();
    const timer = setTimeout(
      () => timeout.reject(rpcError("OMP_RPC_TIMEOUT", "omp rpc did not become ready in time.")),
      READY_TIMEOUT_MS,
    );
    timeout.promise.catch(() => {});
    try {
      await Promise.race([managed.ready, timeout.promise]);
    } finally {
      clearTimeout(timer);
    }
  }

  private async fetchState(managed: ManagedSession): Promise<Record<string, unknown>> {
    const res = await this.sendCommand(managed, { type: "get_state" });
    if (res.success !== true) {
      throw rpcError("OMP_RPC_ERROR", String(res.error ?? "get_state failed"));
    }
    return (res.data && typeof res.data === "object" ? res.data : {}) as Record<string, unknown>;
  }

  private sendCommand(
    managed: ManagedSession,
    command: Record<string, unknown>,
    timeoutMs = COMMAND_TIMEOUT_MS,
  ): Promise<Record<string, unknown>> {
    const id = `br_${++managed.nextCommandId}`;
    const { promise, resolve, reject } = Promise.withResolvers<Record<string, unknown>>();
    if (!this.writeJsonLine(managed, { id, ...command })) {
      reject(rpcError("OMP_RPC_EXITED", "omp rpc stdin is not writable."));
      return promise;
    }
    const timer = setTimeout(() => {
      managed.pendingCommands.delete(id);
      reject(rpcError("OMP_RPC_TIMEOUT", `omp rpc command timed out: ${String(command.type)}`));
    }, timeoutMs);
    managed.pendingCommands.set(id, { resolve, reject, timer });
    return promise;
  }

  private requireSession(sessionId: string): ManagedSession {
    const managed = this.sessions.get(sessionId);
    if (!managed) {
      throw rpcError("SESSION_NOT_FOUND", `Session ${sessionId} is not running.`);
    }
    return managed;
  }

  private writeJsonLine(managed: ManagedSession, obj: Record<string, unknown>): boolean {
    const stdin = managed.process.stdin;
    if (!stdin || typeof stdin === "number") return false;
    try {
      stdin.write(`${JSON.stringify(obj)}\n`);
      return true;
    } catch {
      return false;
    }
  }

  private emit(managed: ManagedSession, eventType: string, payload: Record<string, unknown>): void {
    if (this.sessions.get(managed.sessionId) !== managed) return;
    this.onEvent(managed.sessionId, eventType, payload);
  }

  private async consumeStdout(managed: ManagedSession): Promise<void> {
    const stdout = managed.process.stdout;
    if (!stdout || typeof stdout === "number") return;
    const decoder = new TextDecoder("utf-8");
    const reader = stdout.getReader();
    let remainder = "";

    try {
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        remainder += decoder.decode(value, { stream: true });
        const lines = remainder.split(/\r?\n/);
        remainder = lines.pop() ?? "";
        for (const line of lines) {
          const trimmed = line.trim();
          if (!trimmed) continue;
          this.handleRpcLine(managed, trimmed);
        }
      }
    } catch {
      // Stream closed when process terminates.
    } finally {
      reader.releaseLock();
    }
  }

  private async consumeStderr(managed: ManagedSession): Promise<void> {
    const stderr = managed.process.stderr;
    if (!stderr || typeof stderr === "number") return;
    const decoder = new TextDecoder("utf-8");
    const reader = stderr.getReader();
    try {
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        const text = decoder.decode(value, { stream: true }).trim();
        if (text) {
          console.error(`[omp:${managed.sessionId}] ${text}`);
        }
      }
    } catch {
      // Ignore closed stream.
    } finally {
      reader.releaseLock();
    }
  }

  private handleRpcLine(managed: ManagedSession, line: string): void {
    let raw: Record<string, unknown>;
    try {
      raw = JSON.parse(line) as Record<string, unknown>;
    } catch {
      return;
    }
    const type = typeof raw.type === "string" ? raw.type : "";

    switch (type) {
      case "ready": {
        if (!managed.readyDone) {
          managed.readyDone = true;
          managed.resolveReady();
        }
        return;
      }
      case "response": {
        const id = typeof raw.id === "string" ? raw.id : null;
        if (id) {
          const pending = managed.pendingCommands.get(id);
          if (pending) {
            clearTimeout(pending.timer);
            managed.pendingCommands.delete(id);
            pending.resolve(raw);
          }
        }
        return;
      }
      case "message_update": {
        const assistantEvent =
          raw.assistantMessageEvent && typeof raw.assistantMessageEvent === "object"
            ? (raw.assistantMessageEvent as Record<string, unknown>)
            : null;
        if (!assistantEvent) return;
        const delta = typeof assistantEvent.delta === "string" ? assistantEvent.delta : "";
        if (!delta) return;
        if (assistantEvent.type === "text_delta") {
          this.emit(managed, "session.delta", {
            entryId: raw.messageId ?? null,
            channel: "assistant",
            text: delta,
          });
        } else if (assistantEvent.type === "thinking_delta") {
          this.emit(managed, "session.delta", {
            entryId: raw.messageId ?? null,
            channel: "thinking",
            text: delta,
          });
        }
        return;
      }
      case "tool_execution_start": {
        this.emit(managed, "session.tool_event", {
          callId: String(raw.toolCallId ?? "unknown"),
          name: String(raw.toolName ?? "tool"),
          status: "started",
          summary: stringifyPreview(raw.args, 200),
          outputPreview: "",
        });
        this.onEvent(managed.sessionId, "session.updated", {});
        return;
      }
      case "tool_execution_update": {
        this.emit(managed, "session.tool_event", {
          callId: String(raw.toolCallId ?? "unknown"),
          name: String(raw.toolName ?? "tool"),
          status: "progress",
          summary: "",
          outputPreview: stringifyPreview(raw.partialResult, 400),
        });
        return;
      }
      case "tool_execution_end": {
        this.emit(managed, "session.tool_event", {
          callId: String(raw.toolCallId ?? "unknown"),
          name: String(raw.toolName ?? "tool"),
          status: raw.isError === true ? "failed" : "completed",
          summary: "",
          outputPreview: stringifyPreview(raw.result, 500),
        });
        this.onEvent(managed.sessionId, "session.updated", {});
        return;
      }
      case "agent_start": {
        managed.status = managed.pendingApprovalCount > 0 ? "waiting_input" : "running";
        this.emit(managed, "session.updated", {});
        return;
      }
      case "agent_end": {
        // Non-terminal agent_end can be followed by continuation/async work; session_settled is authoritative.
        const yielded = raw.yielded;
        if (yielded !== false) {
          managed.status = managed.pendingApprovalCount > 0 ? "waiting_input" : "idle";
          this.emit(managed, "session.updated", {});
        }
        return;
      }
      case "session_settled": {
        managed.status = managed.pendingApprovalCount > 0 ? "waiting_input" : "idle";
        this.emit(managed, "session.turn_completed", {
          entryId: null,
          finishReason: "stop",
          error: null,
        });
        this.emit(managed, "session.updated", {});
        this.scheduleIdleClose(managed);
        return;
      }
      case "prompt_result": {
        if (raw.status === "error") {
          const errorInfo = raw.error && typeof raw.error === "object" ? (raw.error as Record<string, unknown>) : {};
          const message = typeof errorInfo.message === "string" ? errorInfo.message : "prompt failed";
          managed.status = managed.pendingApprovalCount > 0 ? "waiting_input" : "idle";
          this.emit(managed, "session.turn_completed", {
            entryId: null,
            finishReason: "error",
            error: message,
          });
          this.emit(managed, "session.updated", {});
          this.scheduleIdleClose(managed);
        }
        return;
      }
      case "extension_ui_request": {
        this.handleUiRequest(managed, raw);
        return;
      }
      case "notice": {
        if (raw.level === "error") {
          console.error(`[omp:${managed.sessionId}] notice: ${String(raw.message ?? "")}`);
        }
        return;
      }
      case "extension_error": {
        console.error(
          `[omp:${managed.sessionId}] extension error (${String(raw.extensionPath ?? "")}): ${String(raw.error ?? "")}`,
        );
        return;
      }
      default:
        // Other session events (message_start/message_end/turn_*/queue_update/...) are not needed by the mobile UI.
        return;
    }
  }

  private handleUiRequest(managed: ManagedSession, raw: Record<string, unknown>): void {
    const method = typeof raw.method === "string" ? raw.method : "";
    const id = typeof raw.id === "string" ? raw.id : `ui_${randomBytes(4).toString("hex")}`;

    if (method === "cancel") {
      const targetId = typeof raw.targetId === "string" ? raw.targetId : "";
      if (targetId && managed.pendingUi.delete(targetId)) {
        if (managed.pendingApprovalCount > 0) managed.pendingApprovalCount -= 1;
        if (managed.pendingApprovalCount === 0 && managed.status === "waiting_input") {
          managed.status = "running";
        }
        this.emit(managed, "session.updated", {});
      }
      return;
    }

    // Fire-and-forget presentation / host-side actions.
    if (
      method === "notify" ||
      method === "setStatus" ||
      method === "setWidget" ||
      method === "setTitle" ||
      method === "set_editor_text" ||
      method === "open_url"
    ) {
      return;
    }

    if (method === "form") {
      // HTML form cannot be rendered by the mobile sheet yet; cancel so the tool does not hang.
      this.writeJsonLine(managed, { type: "extension_ui_response", id, cancelled: true });
      return;
    }

    let payload: Record<string, unknown>;
    let pending: PendingUiRequest;

    if (method === "select") {
      const title = typeof raw.title === "string" ? raw.title : "需要选择";
      const options = Array.isArray(raw.options)
        ? raw.options.filter((opt): opt is string => typeof opt === "string")
        : [];
      const approval = raw.approval === true;
      const multi = raw.selectionMarker === "checkbox";
      const optionDetails = Array.isArray(raw.optionDetails) ? raw.optionDetails : [];
      const descriptions = options
        .map((label, index) => {
          const detail = optionDetails[index];
          const description =
            detail && typeof detail === "object" && typeof (detail as Record<string, unknown>).description === "string"
              ? String((detail as Record<string, unknown>).description)
              : "";
          return description ? `${label}: ${description}` : "";
        })
        .filter(Boolean);
      const detailParts: string[] = [];
      if (descriptions.length > 0) detailParts.push(descriptions.join("\n"));
      if (typeof raw.planFilePath === "string") detailParts.push(`Plan: ${raw.planFilePath}`);
      if (typeof raw.toolCallId === "string") detailParts.push(`Tool call: ${raw.toolCallId}`);
      payload = {
        requestId: id,
        kind: approval ? "approval" : "choice",
        title,
        detail: detailParts.join("\n"),
        options,
        multi,
      };
      pending = { id, method, options };
    } else if (method === "confirm") {
      const title = typeof raw.title === "string" ? raw.title : "确认";
      payload = {
        requestId: id,
        kind: "confirm",
        title,
        detail: typeof raw.message === "string" ? raw.message : "",
        options: [],
      };
      pending = { id, method, options: [] };
    } else if (method === "input") {
      payload = {
        requestId: id,
        kind: "text",
        title: typeof raw.title === "string" ? raw.title : "输入",
        detail: "",
        placeholder: typeof raw.placeholder === "string" ? raw.placeholder : "",
        options: [],
      };
      pending = { id, method, options: [] };
    } else if (method === "editor") {
      payload = {
        requestId: id,
        kind: "text",
        title: typeof raw.title === "string" ? raw.title : "编辑",
        detail: "",
        placeholder: "",
        prefill: typeof raw.prefill === "string" ? raw.prefill : "",
        options: [],
      };
      pending = { id, method, options: [] };
    } else if (method === "ask") {
      const questions = Array.isArray(raw.questions) ? raw.questions : [];
      if (questions.length !== 1) {
        // Multi-question forms are not supported by the mobile sheet yet; cancel instead of blocking the agent.
        this.writeJsonLine(managed, { type: "extension_ui_response", id, cancelled: true });
        return;
      }
      const q = questions[0] as Record<string, unknown>;
      const rawOptions = Array.isArray(q.options) ? q.options : [];
      const options = rawOptions
        .map((opt) =>
          opt && typeof opt === "object" && typeof (opt as Record<string, unknown>).label === "string"
            ? String((opt as Record<string, unknown>).label)
            : "",
        )
        .filter(Boolean);
      const header = typeof q.header === "string" && q.header ? `${q.header}: ` : "";
      const questionText = typeof q.question === "string" ? q.question : "请回答";
      const multi = q.multi === true;
      payload = {
        requestId: id,
        kind: options.length > 0 ? "choice" : "text",
        title: `${header}${questionText}`,
        detail: "",
        options,
        multi,
      };
      pending = {
        id,
        method,
        options,
        questions: [
          {
            id: typeof q.id === "string" ? q.id : "question",
            options: options.map((label) => ({ label })),
            multi,
          },
        ],
      };
    } else {
      // Unknown dialog type: cancel so the agent does not hang waiting for a reply.
      this.writeJsonLine(managed, { type: "extension_ui_response", id, cancelled: true });
      return;
    }

    managed.pendingUi.set(id, pending);
    managed.pendingApprovalCount += 1;
    managed.status = "waiting_input";
    this.emit(managed, "session.input_required", payload);
    this.emit(managed, "session.updated", {});
  }
}
