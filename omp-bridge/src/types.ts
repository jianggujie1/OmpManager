export const PROTOCOL_VERSION = 1;

export type SessionStatus = "idle" | "running" | "waiting_input" | "error" | "archived";

export type EntryKind =
  | "message"
  | "tool_call"
  | "tool_result"
  | "thinking"
  | "approval"
  | "system"
  | "unknown";

export interface HostInfo {
  hostId: string;
  hostname: string;
  os: NodeJS.Platform;
  arch: string;
  pathSep: string;
  ompVersion: string;
  protocolVersion: number;
}

export interface SessionSummary {
  sessionId: string;
  title: string;
  cwd: string;
  status: SessionStatus;
  pendingApprovalCount: number;
  modelRole: string;
  leafId: string | null;
  entryCount: number;
  createdAt: string;
  updatedAt: string;
}

export interface ToolCallSummary {
  callId: string;
  name: string;
  summary: string;
  status: "started" | "progress" | "completed" | "failed";
}

export interface SessionEntryImage {
  blobId: string;
  mimeType: string;
}

export interface SessionEntryDTO {
  id: string;
  parentId: string | null;
  index: number;
  kind: EntryKind;
  role?: string;
  timestamp: string;
  content?: string;
  images?: SessionEntryImage[];
  toolCalls?: ToolCallSummary[];
  raw: unknown | null;
}

export interface WsInboundMessage {
  id?: string;
  type:
    | "client.ping"
    | "session.subscribe"
    | "session.unsubscribe"
    | "session.create"
    | "session.resume"
    | "session.set_model_role"
    | "session.prompt"
    | "session.abort"
    | "session.respond"
    | "session.close";
  sessionId?: string;
  payload?: Record<string, unknown>;
}

export interface WsOutboundMessage {
  seq?: number | null;
  epoch: string;
  ts: string;
  replyTo?: string;
  sessionId?: string;
  type: string;
  payload: Record<string, unknown>;
}

export interface ApiErrorBody {
  error: {
    code: string;
    message: string;
    retryable: boolean;
  };
}

export interface PairedDevice {
  deviceId: string;
  deviceName: string;
  platform: string;
  tokenHash: string;
  createdAt: string;
  lastSeenAt: string;
}

export interface BridgeStateFile {
  hostId: string;
  devices: PairedDevice[];
  activePairCode?: {
    code: string;
    expiresAt: string;
    attempts: number;
  } | null;
}
