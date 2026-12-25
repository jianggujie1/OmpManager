import { randomBytes } from "node:crypto";
import { findOmpBinary } from "../platform/paths.ts";
import { killProcessTree, spawnOmpRpc } from "../platform/process.ts";
import type { SessionStatus } from "../types.ts";

export interface ManagedSession {
  sessionId: string;
  cwd: string;
  modelRole: string;
  status: SessionStatus;
  pendingApprovalCount: number;
  process: ReturnType<typeof spawnOmpRpc>;
}

export type RpcEventSink = (sessionId: string, eventType: string, payload: Record<string, unknown>) => void;

export class RpcManager {
  private sessions = new Map<string, ManagedSession>();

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

  createOrResume(opts: {
    sessionId?: string;
    cwd: string;
    modelRole?: string;
    tools?: string[];
  }): string {
    const binary = findOmpBinary();
    if (!binary) {
      throw Object.assign(new Error("omp binary not found on host."), { code: "OMP_BINARY_MISSING" });
    }
    const sessionId = opts.sessionId || `sess_${randomBytes(6).toString("hex")}`;
    if (this.sessions.has(sessionId)) {
      throw Object.assign(new Error(`Session ${sessionId} is already running.`), { code: "SESSION_ALREADY_RUNNING" });
    }

    const args = ["--mode", "rpc"];
    if (opts.tools && opts.tools.length > 0) {
      args.push("--tools", opts.tools.join(","));
    }

    const proc = spawnOmpRpc({ binary, cwd: opts.cwd, args });
    const managed: ManagedSession = {
      sessionId,
      cwd: opts.cwd,
      modelRole: opts.modelRole || "default",
      status: "idle",
      pendingApprovalCount: 0,
      process: proc,
    };
    this.sessions.set(sessionId, managed);

    this.consumeStdout(managed);
    this.consumeStderr(managed);

    proc.exited.then((code) => {
      const current = this.sessions.get(sessionId);
      if (current) {
        current.status = code === 0 ? "idle" : "error";
        this.sessions.delete(sessionId);
      }
      this.onEvent(sessionId, "session.turn_completed", {
        entryId: null,
        finishReason: code === 0 ? "stop" : "error",
        error: code === 0 ? null : `omp rpc exited with code ${code}`,
      });
    });

    return sessionId;
  }

  sendPrompt(sessionId: string, text: string, modelRole?: string): void {
    const managed = this.requireSession(sessionId);
    if (modelRole) managed.modelRole = modelRole;
    managed.status = "running";
    // Align command shape with can1357/oh-my-pi docs/rpc.md if your version differs.
    this.writeJsonLine(managed, { type: "prompt", message: text, ...(modelRole ? { modelRole } : {}) });
  }

  abort(sessionId: string): void {
    const managed = this.requireSession(sessionId);
    this.writeJsonLine(managed, { type: "abort" });
    managed.status = "idle";
  }

  respond(
    sessionId: string,
    payload: { requestId: string; decision?: string; selectedOptions?: string[]; text?: string },
  ): void {
    const managed = this.requireSession(sessionId);
    this.writeJsonLine(managed, {
      type: "extension_ui_response",
      id: payload.requestId,
      decision: payload.decision,
      selectedOptions: payload.selectedOptions,
      value: payload.text,
    });
    if (managed.pendingApprovalCount > 0) managed.pendingApprovalCount -= 1;
    if (managed.pendingApprovalCount === 0 && managed.status === "waiting_input") {
      managed.status = "running";
    }
  }

  async close(sessionId: string, force = false): Promise<void> {
    const managed = this.sessions.get(sessionId);
    if (!managed) return;
    this.sessions.delete(sessionId);
    await killProcessTree(managed.process.pid, force);
  }

  async shutdownAll(): Promise<void> {
    const ids = Array.from(this.sessions.keys());
    await Promise.all(ids.map((id) => this.close(id, true)));
  }

  private requireSession(sessionId: string): ManagedSession {
    const managed = this.sessions.get(sessionId);
    if (!managed) {
      throw Object.assign(new Error(`Session ${sessionId} is not running.`), { code: "SESSION_NOT_FOUND" });
    }
    return managed;
  }

  private writeJsonLine(managed: ManagedSession, obj: Record<string, unknown>): void {
    const stdin = managed.process.stdin;
    if (!stdin || typeof stdin === "number") return;
    stdin.write(`${JSON.stringify(obj)}\n`);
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
      this.onEvent(managed.sessionId, "session.delta", {
        entryId: null,
        channel: "assistant",
        text: line,
      });
      return;
    }

    const type = typeof raw.type === "string" ? raw.type : "unknown";

    if (type === "message_update" || type === "text_delta") {
      const text =
        typeof raw.delta === "string"
          ? raw.delta
          : typeof raw.text === "string"
            ? raw.text
            : "";
      if (text) {
        this.onEvent(managed.sessionId, "session.delta", {
          entryId: raw.entryId ?? null,
          channel: raw.channel === "thinking" ? "thinking" : "assistant",
          text,
        });
      }
      return;
    }

    if (type.startsWith("tool_execution")) {
      const status =
        type === "tool_execution_start"
          ? "started"
          : type === "tool_execution_end"
            ? "completed"
            : "progress";
      this.onEvent(managed.sessionId, "session.tool_event", {
        callId: raw.toolCallId ?? raw.callId ?? "unknown",
        name: raw.toolName ?? raw.name ?? "tool",
        status,
        summary: raw.summary ?? "",
        outputPreview: typeof raw.result === "string" ? raw.result.slice(0, 500) : "",
      });
      return;
    }

    if (type === "extension_ui_request" || type === "approval_request") {
      managed.status = "waiting_input";
      managed.pendingApprovalCount += 1;
      this.onEvent(managed.sessionId, "session.input_required", {
        requestId: raw.id ?? `ask_${randomBytes(4).toString("hex")}`,
        kind: raw.kind ?? "approval",
        title: raw.title ?? "Input required",
        detail: raw.message ?? raw.detail ?? "",
        options: Array.isArray(raw.options) ? raw.options : [],
        expiresAt: null,
      });
      return;
    }

    if (type === "agent_end" || type === "turn_end") {
      managed.status = "idle";
      this.onEvent(managed.sessionId, "session.turn_completed", {
        entryId: raw.entryId ?? null,
        finishReason: "stop",
        error: null,
      });
      return;
    }

    // Forward unrecognized RPC events as raw payload for forward compatibility.
    this.onEvent(managed.sessionId, "session.delta", {
      entryId: null,
      channel: "assistant",
      text: "",
      raw,
    });
  }
}
