import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import path from "node:path";
import { getSessionsDir } from "../platform/paths.ts";
import type { EntryKind, SessionEntryDTO, SessionSummary } from "../types.ts";

const TITLE_SLOT_BYTES = 256;

interface ParsedSessionFile {
  sessionId: string;
  title: string;
  cwd: string;
  createdAt: string;
  updatedAt: string;
  leafId: string | null;
  entries: SessionEntryDTO[];
}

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

function normalizeEntry(raw: Record<string, unknown>, index: number): SessionEntryDTO {
  const id = typeof raw.id === "string" ? raw.id : `entry_${index}`;
  const parentId = typeof raw.parentId === "string" ? raw.parentId : null;
  const timestamp =
    typeof raw.timestamp === "string"
      ? raw.timestamp
      : typeof raw.ts === "string"
        ? raw.ts
        : new Date(0).toISOString();

  const rawType = typeof raw.type === "string" ? raw.type : "unknown";
  let kind: EntryKind = "unknown";
  if (rawType === "message" || rawType === "user" || rawType === "assistant") kind = "message";
  else if (rawType === "tool_call" || rawType === "toolCall") kind = "tool_call";
  else if (rawType === "tool_result" || rawType === "toolResult") kind = "tool_result";
  else if (rawType === "thinking") kind = "thinking";
  else if (rawType === "approval") kind = "approval";
  else if (rawType === "system") kind = "system";

  const messageObj =
    raw.message && typeof raw.message === "object" ? (raw.message as Record<string, unknown>) : raw;
  const role = typeof messageObj.role === "string" ? messageObj.role : rawType === "user" ? "user" : undefined;

  let content: string | undefined;
  if (typeof messageObj.content === "string") {
    content = messageObj.content;
  } else if (Array.isArray(messageObj.content)) {
    content = messageObj.content
      .map((part) => {
        if (typeof part === "string") return part;
        if (part && typeof part === "object" && typeof (part as Record<string, unknown>).text === "string") {
          return (part as Record<string, unknown>).text;
        }
        return "";
      })
      .filter(Boolean)
      .join("\n");
  }

  return {
    id,
    parentId,
    index,
    kind,
    ...(role ? { role } : {}),
    timestamp,
    ...(content ? { content } : {}),
    raw: kind === "unknown" ? raw : null,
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

export class SessionStore {
  private sessionsDir = getSessionsDir();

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

      const entries = records.slice(1).map((r, i) => normalizeEntry(r, i));
      const stat = statSync(filePath);
      const leafId = entries.length > 0 ? entries[entries.length - 1].id : null;
      const createdAt = typeof header.timestamp === "string" ? header.timestamp : stat.birthtime.toISOString();
      const updatedAt = stat.mtime.toISOString();

      return {
        sessionId: header.id,
        title: slotTitle || (typeof header.title === "string" ? header.title : "") || path.basename(filePath, ".jsonl"),
        cwd: typeof header.cwd === "string" ? header.cwd : "",
        createdAt,
        updatedAt,
        leafId,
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
    const files = collectJsonlFiles(this.sessionsDir);
    const items: SessionSummary[] = [];

    for (const file of files) {
      const parsed = this.parseFile(file);
      if (!parsed) continue;
      if (opts.cwd && parsed.cwd !== opts.cwd) continue;
      const runtime = activeState.get(parsed.sessionId);
      const status = runtime?.status ?? "idle";
      if (opts.runningOnly && status !== "running" && status !== "waiting_input") continue;
      items.push({
        sessionId: parsed.sessionId,
        title: parsed.title,
        cwd: parsed.cwd,
        status,
        pendingApprovalCount: runtime?.pendingApprovalCount ?? 0,
        modelRole: runtime?.modelRole ?? "default",
        leafId: parsed.leafId,
        entryCount: parsed.entries.length,
        createdAt: parsed.createdAt,
        updatedAt: parsed.updatedAt,
      });
    }

    items.sort((a, b) => Date.parse(b.updatedAt) - Date.parse(a.updatedAt));
    const limit = Math.min(Math.max(opts.limit ?? 50, 1), 200);
    return items.slice(0, limit);
  }

  findSessionFile(sessionId: string): { filePath: string; cwd: string } | null {
    const files = collectJsonlFiles(this.sessionsDir);
    const matching = files.filter((file) => path.basename(file).includes(sessionId));
    const ordered = matching.length > 0 ? matching : files;
    for (const filePath of ordered) {
      try {
        const { body } = stripOptionalTitleSlot(readFileSync(filePath));
        const newline = body.indexOf("\n");
        const firstLine = (newline === -1 ? body : body.slice(0, newline)).trim();
        if (!firstLine) continue;
        const header = JSON.parse(firstLine) as Record<string, unknown>;
        if (header.type === "session" && header.id === sessionId) {
          return {
            filePath,
            cwd: typeof header.cwd === "string" ? header.cwd : "",
          };
        }
      } catch {
        // Skip unreadable/corrupt files.
      }
    }
    return null;
  }

  getEntries(
    sessionId: string,
    afterIndex?: number,
    limit = 100,
  ): { title: string; leafId: string | null; totalEntries: number; entries: SessionEntryDTO[] } | null {
    const files = collectJsonlFiles(this.sessionsDir);
    for (const file of files) {
      const parsed = this.parseFile(file);
      if (!parsed || parsed.sessionId !== sessionId) continue;
      const start = afterIndex !== undefined ? Math.max(afterIndex + 1, 0) : 0;
      const clampedLimit = Math.min(Math.max(limit, 1), 500);
      return {
        title: parsed.title,
        leafId: parsed.leafId,
        totalEntries: parsed.entries.length,
        entries: parsed.entries.slice(start, start + clampedLimit),
      };
    }
    return null;
  }
}
