import { closeSync, existsSync, openSync, readdirSync, readFileSync, readSync, statSync } from "node:fs";
import path from "node:path";
import { getSessionsDir } from "../platform/paths.ts";
import type { EntryKind, SessionEntryDTO, SessionEntryImage, SessionSummary } from "../types.ts";

const TITLE_SLOT_BYTES = 256;
const HEADER_READ_BYTES = 8192;

interface SessionFileHeader {
  filePath: string;
  sessionId: string;
  continuationOf: string | null;
  cwd: string;
  mtimeMs: number;
}

interface ParsedSessionFile {
  sessionId: string;
  continuationOf: string | null;
  filePath: string;
  title: string;
  cwd: string;
  createdAt: string;
  updatedAt: string;
  latestTurnAt: string | null;
  leafId: string | null;
  modelRole: string;
  entries: SessionEntryDTO[];
}

/** Roles omp writes for automatic model switches that do not correspond to a user role. */
const NON_USER_MODEL_ROLES: Record<string, true> = {
  fallback: true,
  prewalk: true,
  temporary: true,
};

function stripOptionalTitleSlot(rawBuffer: Buffer): { title: string | null; body: string } {
  if (rawBuffer.length >= TITLE_SLOT_BYTES) {
    const slotStr = rawBuffer.subarray(0, TITLE_SLOT_BYTES).toString("utf8").trim();
    if (slotStr.startsWith("{") && slotStr.endsWith("}")) {
      try {
        const slot = JSON.parse(slotStr) as { type?: string; title?: string };
        if (slot.type === "title") {
          return {
            title: typeof slot.title === "string" ? slot.title : null,
            body: rawBuffer.subarray(TITLE_SLOT_BYTES).toString("utf8"),
          };
        }
      } catch {
        // Not a valid title slot; fall through and parse as legacy JSONL.
      }
    }
  }
  return { title: null, body: rawBuffer.toString("utf8") };
}

function extractMessageText(content: unknown): string {
  if (typeof content === "string") return content;
  if (!Array.isArray(content)) return "";
  const parts: string[] = [];
  for (const part of content) {
    if (typeof part === "string") {
      if (part.trim()) parts.push(part);
      continue;
    }
    if (!part || typeof part !== "object") continue;
    const block = part as Record<string, unknown>;
    // Only surface plain text/rich-text blocks; skip thinking, tool calls, images, etc.
    if (typeof block.text === "string" && block.type !== "thinking") {
      if (block.text.trim()) parts.push(block.text);
    }
  }
  return parts.join("\n");
}

function extractMessageImages(content: unknown): SessionEntryImage[] {
  if (!Array.isArray(content)) return [];
  const images: SessionEntryImage[] = [];
  for (const part of content) {
    if (!part || typeof part !== "object") continue;
    const block = part as Record<string, unknown>;
    if (block.type !== "image" || typeof block.data !== "string") continue;
    const raw = block.data.trim();
    const blobId = raw.startsWith("blob:sha256:")
      ? raw.slice("blob:sha256:".length)
      : raw.startsWith("sha256:")
        ? raw.slice("sha256:".length)
        : /^[a-f0-9]{64}$/i.test(raw)
          ? raw
          : "";
    if (!/^[a-f0-9]{64}$/i.test(blobId)) continue;
    const mimeType = typeof block.mimeType === "string" ? block.mimeType : "image/png";
    if (!mimeType.startsWith("image/")) continue;
    images.push({ blobId: blobId.toLowerCase(), mimeType });
  }
  return images;
}

/**
 * Mobile clients only need the conversation itself (user prompts and assistant replies).
 * Metadata records (custom, model_usage, model_change, credential_pin, ...) and internal
 * messages (developer, toolResult, tool calls) are skipped so the transcript stays clean.
 */
function normalizeEntry(raw: Record<string, unknown>, index: number): SessionEntryDTO | null {
  const rawType = typeof raw.type === "string" ? raw.type : "";
  const messageObj =
    raw.message && typeof raw.message === "object" ? (raw.message as Record<string, unknown>) : raw;

  let role: string | undefined;
  if (rawType === "message") {
    role = typeof messageObj.role === "string" ? messageObj.role : undefined;
  } else if (rawType === "user" || rawType === "assistant") {
    role = rawType;
  } else {
    return null;
  }
  if (role !== "user" && role !== "assistant") return null;

  const content = extractMessageText(messageObj.content);
  const images = extractMessageImages(messageObj.content);
  if (!content.trim() && images.length === 0) return null;

  const id = typeof raw.id === "string" ? raw.id : `entry_${index}`;
  const parentId = typeof raw.parentId === "string" ? raw.parentId : null;
  const timestamp =
    typeof raw.timestamp === "string"
      ? raw.timestamp
      : typeof raw.ts === "string"
        ? raw.ts
        : new Date(0).toISOString();

  return {
    id,
    parentId,
    index,
    kind: "message" as EntryKind,
    role,
    timestamp,
    ...(content.trim() ? { content } : {}),
    ...(images.length > 0 ? { images } : {}),
  };
}

function collectJsonlFiles(dir: string): string[] {
  if (!existsSync(dir)) return [];
  const results: string[] = [];
  for (const item of readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, item.name);
    if (item.isDirectory()) {
      results.push(...collectJsonlFiles(full));
    } else if (item.isFile() && item.name.endsWith(".jsonl")) {
      results.push(full);
    }
  }
  return results;
}

function readFileHeader(filePath: string): Record<string, unknown> | null {
  let fd: number | null = null;
  try {
    fd = openSync(filePath, "r");
    const buffer = Buffer.alloc(HEADER_READ_BYTES);
    const bytesRead = readSync(fd, buffer, 0, HEADER_READ_BYTES, 0);
    if (bytesRead <= 0) return null;
    const { body } = stripOptionalTitleSlot(buffer.subarray(0, bytesRead));
    const newline = body.indexOf("\n");
    const firstLine = (newline === -1 ? body : body.slice(0, newline)).trim();
    if (!firstLine) return null;
    const header = JSON.parse(firstLine) as Record<string, unknown>;
    if (header.type !== "session" || typeof header.id !== "string") return null;
    return header;
  } catch {
    return null;
  } finally {
    if (fd !== null) {
      try {
        closeSync(fd);
      } catch {
        // Ignore close errors.
      }
    }
  }
}

function turnTimestamp(entries: SessionEntryDTO[]): string | null {
  for (let i = entries.length - 1; i >= 0; i--) {
    const ts = entries[i]?.timestamp;
    if (typeof ts === "string" && ts.length > 0) return ts;
  }
  return null;
}

function pickBestBranch(branches: ParsedSessionFile[]): ParsedSessionFile {
  const timeOf = (value: string | null) => {
    if (!value) return 0;
    const parsed = Date.parse(value);
    return Number.isFinite(parsed) ? parsed : 0;
  };
  return [...branches].sort((a, b) => {
    const turnDiff = timeOf(b.latestTurnAt) - timeOf(a.latestTurnAt);
    if (turnDiff !== 0) return turnDiff;
    const updatedDiff = timeOf(b.updatedAt) - timeOf(a.updatedAt);
    if (updatedDiff !== 0) return updatedDiff;
    return b.entries.length - a.entries.length;
  })[0]!;
}

export class SessionStore {
  private sessionsDir = getSessionsDir();

  /** Header-only scan of every session file, keyed by session id (newest mtime wins on duplicates). */
  private collectHeaderIndex(): Map<string, SessionFileHeader> {
    const index = new Map<string, SessionFileHeader>();
    for (const filePath of collectJsonlFiles(this.sessionsDir)) {
      const header = readFileHeader(filePath);
      if (!header || typeof header.id !== "string") continue;
      let mtimeMs = 0;
      try {
        mtimeMs = statSync(filePath).mtimeMs;
      } catch {
        continue;
      }
      const existing = index.get(header.id);
      if (existing && existing.mtimeMs >= mtimeMs) continue;
      index.set(header.id, {
        filePath,
        sessionId: header.id,
        continuationOf:
          typeof header.continuationOf === "string" && header.continuationOf ? header.continuationOf : null,
        cwd: typeof header.cwd === "string" ? header.cwd : "",
        mtimeMs,
      });
    }
    return index;
  }

  /** Follows `continuationOf` links to the original (root) session id. */
  private rootOf(sessionId: string, headers: Map<string, SessionFileHeader>): string {
    let current = sessionId;
    const seen = new Set<string>();
    while (!seen.has(current)) {
      seen.add(current);
      const next = headers.get(current)?.continuationOf;
      if (!next || !headers.has(next)) break;
      current = next;
    }
    return current;
  }

  private resolveBranch(sessionId: string): ParsedSessionFile | null {
    const headers = this.collectHeaderIndex();
    if (!headers.has(sessionId)) return null;
    const root = this.rootOf(sessionId, headers);
    const parsed: ParsedSessionFile[] = [];
    for (const header of headers.values()) {
      if (this.rootOf(header.sessionId, headers) !== root) continue;
      const candidate = this.parseFile(header.filePath);
      if (candidate) parsed.push(candidate);
    }
    if (parsed.length === 0) return null;
    return pickBestBranch(parsed);
  }

  private parseFile(filePath: string): ParsedSessionFile | null {
    try {
      const rawBuffer = readFileSync(filePath);
      const { title: slotTitle, body } = stripOptionalTitleSlot(rawBuffer);
      const lines = body.split(/\r?\n/);
      const records: Record<string, unknown>[] = [];
      for (const line of lines) {
        const trimmed = line.trim();
        if (!trimmed) continue;
        try {
          records.push(JSON.parse(trimmed) as Record<string, unknown>);
        } catch {
          // Lenient JSONL parser: skip malformed lines.
        }
      }
      if (records.length === 0) return null;

      const header = records[0];
      if (header.type !== "session" || typeof header.id !== "string") {
        return null;
      }

      const rawEntries: SessionEntryDTO[] = [];
      for (const record of records.slice(1)) {
        const entry = normalizeEntry(record, rawEntries.length);
        if (entry) rawEntries.push(entry);
      }
      // Each round = one user prompt + the final assistant reply of that round.
      // Intermediate assistant narration before tool calls is noise on a phone screen.
      const entries: SessionEntryDTO[] = [];
      let pendingUser: SessionEntryDTO | null = null;
      let lastAssistant: SessionEntryDTO | null = null;
      const flush = () => {
        if (pendingUser) {
          pendingUser.index = entries.length;
          entries.push(pendingUser);
          pendingUser = null;
        }
        if (lastAssistant) {
          lastAssistant.index = entries.length;
          entries.push(lastAssistant);
          lastAssistant = null;
        }
      };
      for (const entry of rawEntries) {
        if (entry.role === "user") {
          flush();
          pendingUser = entry;
        } else {
          lastAssistant = entry;
        }
      }
      flush();
      let latestTitleChange = "";
      let modelRole = typeof header.role === "string" && header.role ? header.role : "default";
      for (const record of records.slice(1)) {
        if (
          record.type === "title_change" &&
          typeof record.title === "string" &&
          record.title.trim().length > 0
        ) {
          latestTitleChange = record.title;
        }
        if (record.type === "model_change") {
          const role = typeof record.role === "string" ? record.role : "";
          modelRole = role && !NON_USER_MODEL_ROLES[role] ? role : "default";
        }
      }
      const stat = statSync(filePath);
      const leafId = entries.length > 0 ? entries[entries.length - 1].id : null;
      const createdAt = typeof header.timestamp === "string" ? header.timestamp : stat.birthtime.toISOString();
      const updatedAt = stat.mtime.toISOString();

      return {
        sessionId: header.id,
        continuationOf:
          typeof header.continuationOf === "string" && header.continuationOf ? header.continuationOf : null,
        filePath,
        title:
          slotTitle ||
          latestTitleChange ||
          (typeof header.title === "string" ? header.title : "") ||
          (typeof header.cwd === "string" && header.cwd ? path.basename(header.cwd) : "") ||
          "未命名会话",
        cwd: typeof header.cwd === "string" ? header.cwd : "",
        createdAt,
        updatedAt,
        latestTurnAt: turnTimestamp(rawEntries) ?? turnTimestamp(entries),
        leafId,
        modelRole,
        entries,
      };
    } catch {
      return null;
    }
  }

  listSummaries(
    activeState: Map<string, { status: SessionSummary["status"]; pendingApprovalCount: number; modelRole: string }>,
    opts: { cwd?: string; runningOnly?: boolean; limit?: number } = {},
  ): SessionSummary[] {
    const headers = this.collectHeaderIndex();
    const groups = new Map<string, SessionFileHeader[]>();
    for (const header of headers.values()) {
      if (opts.cwd && header.cwd !== opts.cwd) continue;
      const root = this.rootOf(header.sessionId, headers);
      const list = groups.get(root) ?? [];
      list.push(header);
      groups.set(root, list);
    }

    const items: SessionSummary[] = [];
    for (const members of groups.values()) {
      const parsed: ParsedSessionFile[] = [];
      for (const member of members) {
        const branch = this.parseFile(member.filePath);
        if (branch) parsed.push(branch);
      }
      if (parsed.length === 0) continue;
      // A lease move-off copies the whole conversation into a sibling file; collapse the
      // continuation family into one logical session, represented by the branch with the
      // newest real turn (file mtime is unreliable: activation records bump it).
      const best = pickBestBranch(parsed);

      let runtime:
        | { status: SessionSummary["status"]; pendingApprovalCount: number; modelRole: string }
        | undefined;
      for (const branch of parsed) {
        const candidate = activeState.get(branch.sessionId);
        if (!candidate) continue;
        if (!runtime || candidate.status !== "idle" || candidate.pendingApprovalCount > 0) {
          runtime = candidate;
        }
      }
      const status = runtime?.status ?? "idle";
      if (opts.runningOnly && status !== "running" && status !== "waiting_input") continue;
      items.push({
        sessionId: best.sessionId,
        title: best.title,
        cwd: best.cwd,
        status,
        pendingApprovalCount: runtime?.pendingApprovalCount ?? 0,
        modelRole: runtime?.modelRole ?? best.modelRole,
        leafId: best.leafId,
        entryCount: best.entries.length,
        createdAt: best.createdAt,
        updatedAt: best.updatedAt,
      });
    }

    items.sort((a, b) => Date.parse(b.updatedAt) - Date.parse(a.updatedAt));
    const limit = Math.min(Math.max(opts.limit ?? 50, 1), 200);
    return items.slice(0, limit);
  }

  findSessionFile(sessionId: string): { filePath: string; cwd: string; modelRole: string } | null {
    const branch = this.resolveBranch(sessionId);
    if (!branch) return null;
    return { filePath: branch.filePath, cwd: branch.cwd, modelRole: branch.modelRole };
  }

  getEntries(
    sessionId: string,
    afterIndex?: number,
    limit = 100,
  ): {
    title: string;
    leafId: string | null;
    totalEntries: number;
    entries: SessionEntryDTO[];
    resolvedSessionId: string;
  } | null {
    const branch = this.resolveBranch(sessionId);
    if (!branch) return null;
    const start = afterIndex !== undefined ? Math.max(afterIndex + 1, 0) : 0;
    const clampedLimit = Math.min(Math.max(limit, 1), 500);
    return {
      title: branch.title,
      leafId: branch.leafId,
      totalEntries: branch.entries.length,
      entries: branch.entries.slice(start, start + clampedLimit),
      resolvedSessionId: branch.sessionId,
    };
  }
}
