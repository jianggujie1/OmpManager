import { existsSync, readdirSync, statSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import type { ServerWebSocket } from "bun";
import { AuthStore } from "./core/auth.ts";
import { EventBuffer } from "./core/event_buffer.ts";
import { getConfiguredModelRolesMap } from "./core/model_roles.ts";
import { RpcManager } from "./core/rpc_manager.ts";
import { SessionStore } from "./core/session_store.ts";
import { StatsReader } from "./core/stats_reader.ts";
import { findOmpBinary, getBlobsDir } from "./platform/paths.ts";
import { probeOmpVersion } from "./platform/process.ts";
import { detectTailscaleInfo } from "./platform/tailscale.ts";
import {
  type ApiErrorBody,
  PROTOCOL_VERSION,
  type WsInboundMessage,
  type WsOutboundMessage,
} from "./types.ts";

interface WsClientData {
  deviceId: string;
  subscribedSessions: Set<string>;
}
const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization",
};
function jsonResponse(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8" ,...CORS_HEADERS},
  });
}

function errorResponse(code: string, message: string, status: number, retryable = false): Response {
  const body: ApiErrorBody = { error: { code, message, retryable } };
  return jsonResponse(body, status);
}

function extractBearer(req: Request): string | null {
  const auth = req.headers.get("authorization");
  if (!auth?.toLowerCase().startsWith("bearer ")) return null;
  return auth.slice(7).trim() || null;
}

export async function startBridgeServer() {
  const host = process.env.OMP_BRIDGE_HOST || "127.0.0.1";
  const port = Number(process.env.OMP_BRIDGE_PORT || 8787);
  const startedAt = Date.now();

  const auth = new AuthStore();
  const eventBuffer = new EventBuffer(2000);
  const sessionStore = new SessionStore();
  const statsReader = new StatsReader();
  const clients = new Set<ServerWebSocket<WsClientData>>();

  const ompBinary = findOmpBinary();
  const ompVersion = await probeOmpVersion(ompBinary);
  const tailscale = await detectTailscaleInfo();

  const broadcastEvent = (envelope: WsOutboundMessage) => {
    const serialized = JSON.stringify(envelope);
    for (const ws of clients) {
      const targetSession = envelope.sessionId;
      if (
        !targetSession ||
        envelope.type === "session.updated" ||
        envelope.type === "session.input_required" ||
        ws.data.subscribedSessions.size === 0 ||
        ws.data.subscribedSessions.has(targetSession)
      ) {
        ws.send(serialized);
      }
    }
  };

  const rpcManager = new RpcManager((sessionId, eventType, payload) => {
    const envelope = eventBuffer.append({
      sessionId,
      type: eventType,
      payload,
    });
    broadcastEvent(envelope);
  });

  const server = Bun.serve<WsClientData>({
    hostname: host,
    port,
    async fetch(req, srv) {
      const url = new URL(req.url);
      const { pathname } = url;
      if (req.method === "OPTIONS") {
        return new Response(null, { status: 204, headers: CORS_HEADERS });
      }
      // WebSocket upgrade
      if (pathname === "/ws") {
        const token = url.searchParams.get("token") || extractBearer(req);
        const device = auth.verifyToken(token);
        if (!device) {
          return errorResponse("AUTH_INVALID", "Invalid or revoked token.", 401);
        }
        const ok = srv.upgrade(req, {
          data: {
            deviceId: device.deviceId,
            subscribedSessions: new Set<string>(),
          },
        });
        if (!ok) {
          return errorResponse("INTERNAL_ERROR", "WebSocket upgrade failed.", 500, true);
        }
        return undefined;
      }

      // Public endpoints
      if (pathname === "/api/health" && req.method === "GET") {
        return jsonResponse({
          hostId: auth.getHostId(),
          hostname: os.hostname(),
          os: process.platform,
          arch: process.arch,
          pathSep: path.sep,
          tailnetUrl: tailscale.httpsUrl,
          ompBinaryFound: Boolean(findOmpBinary()),
          ompVersion,
          protocolVersion: PROTOCOL_VERSION,
          activeSessions: rpcManager.getActiveCount(),
          latestSeq: eventBuffer.getLatestSeq(),
          uptimeSec: Math.floor((Date.now() - startedAt) / 1000),
        });
      }

      if (pathname === "/api/pair" && req.method === "POST") {
        let body: { pairCode?: string; deviceName?: string; platform?: string };
        try {
          body = (await req.json()) as typeof body;
        } catch {
          return errorResponse("INVALID_PAYLOAD", "Invalid JSON body.", 400);
        }
        if (!body.pairCode) {
          return errorResponse("INVALID_PAYLOAD", "Missing pairCode.", 400);
        }
        const result = auth.exchangePairCode(
          body.pairCode,
          body.deviceName || "Flutter Client",
          body.platform || "unknown",
        );
        if (!result.ok) {
          return result.reason === "rate_limited"
            ? errorResponse("RATE_LIMITED", "Too many invalid pairing attempts.", 429, true)
            : errorResponse("PAIR_CODE_INVALID", "Pair code is invalid or expired.", 401);
        }
        return jsonResponse({
          deviceId: result.deviceId,
          token: result.token,
          host: {
            hostId: auth.getHostId(),
            hostname: os.hostname(),
            os: process.platform,
            arch: process.arch,
            pathSep: path.sep,
            ompVersion,
            protocolVersion: PROTOCOL_VERSION,
          },
        });
      }

      // Protected endpoints
      const device = auth.verifyToken(extractBearer(req));
      if (!device) {
        return errorResponse("AUTH_INVALID", "Missing or invalid Bearer token.", 401);
      }

      if (pathname === "/api/devices" && req.method === "GET") {
        return jsonResponse({ items: auth.listDevices() });
      }

      const revokeMatch = pathname.match(/^\/api\/devices\/([^/]+)$/);
      if (revokeMatch && req.method === "DELETE") {
        const deleted = auth.revokeDevice(revokeMatch[1]);
        if (!deleted) {
          return errorResponse("INVALID_PAYLOAD", "Device not found.", 404);
        }
        return jsonResponse({ ok: true });
      }

      const blobMatch = pathname.match(/^\/api\/blobs\/([^/]+)$/);
      if (blobMatch && req.method === "GET") {
        const blobId = decodeURIComponent(blobMatch[1]).toLowerCase();
        if (!/^[a-f0-9]{64}$/.test(blobId)) {
          return errorResponse("INVALID_PAYLOAD", "Invalid blob id.", 400);
        }
        const blobsDir = getBlobsDir();
        let fileName: string | null = null;
        if (existsSync(blobsDir)) {
          try {
            fileName =
              readdirSync(blobsDir).find((name) => name === blobId || name.startsWith(`${blobId}.`)) ?? null;
          } catch {
            fileName = null;
          }
        }
        if (!fileName) {
          return errorResponse("BLOB_NOT_FOUND", "Blob not found.", 404);
        }
        const filePath = path.join(blobsDir, fileName);
        return new Response(Bun.file(filePath), {
          headers: { "Cache-Control": "private, max-age=86400", ...CORS_HEADERS },
        });
      }

      const assetMatch = pathname.match(/^\/api\/sessions\/([^/]+)\/asset$/);
      if (assetMatch && req.method === "GET") {
        const sessionId = decodeURIComponent(assetMatch[1]);
        const requestedPath = url.searchParams.get("path") || "";
        if (!requestedPath.trim()) {
          return errorResponse("INVALID_PAYLOAD", "Missing path.", 400);
        }
        const located = sessionStore.findSessionFile(sessionId);
        if (!located) {
          return errorResponse("SESSION_NOT_FOUND", `Session ${sessionId} not found.`, 404);
        }
        let expanded = requestedPath.trim();
        if (expanded.startsWith("~/")) {
          expanded = path.join(os.homedir(), expanded.slice(2));
        }
        const resolved = path.isAbsolute(expanded)
          ? path.resolve(expanded)
          : path.resolve(located.cwd || process.cwd(), expanded);
        const ext = path.extname(resolved).toLowerCase().slice(1);
        const assetTypes: Record<string, string> = {
          png: "image/png",
          jpg: "image/jpeg",
          jpeg: "image/jpeg",
          webp: "image/webp",
          gif: "image/gif",
          bmp: "image/bmp",
        };
        const contentType = assetTypes[ext];
        if (!contentType) {
          return errorResponse("UNSUPPORTED_MEDIA", "Only image assets are served.", 415);
        }
        if (!existsSync(resolved)) {
          return errorResponse("ASSET_NOT_FOUND", "Asset not found.", 404);
        }
        let size = 0;
        try {
          const stat = statSync(resolved);
          if (!stat.isFile()) {
            return errorResponse("ASSET_NOT_FOUND", "Asset is not a file.", 404);
          }
          size = stat.size;
        } catch {
          return errorResponse("ASSET_NOT_FOUND", "Asset not accessible.", 404);
        }
        if (size > 20 * 1024 * 1024) {
          return errorResponse("ASSET_TOO_LARGE", "Asset exceeds 20 MB.", 413);
        }
        return new Response(Bun.file(resolved), {
          headers: {
            "Content-Type": contentType,
            "Cache-Control": "private, max-age=300",
            ...CORS_HEADERS,
          },
        });
      }

      if (pathname === "/api/config/models" && req.method === "GET") {
        return jsonResponse({
          roles: getConfiguredModelRolesMap(),
          availableModels: [],
        });
      }

      if (pathname === "/api/sessions" && req.method === "GET") {
        const cwd = url.searchParams.get("cwd") || undefined;
        const runningOnly = url.searchParams.get("running") === "true";
        const limit = Number(url.searchParams.get("limit") || 50);
        const items = sessionStore.listSummaries(rpcManager.getRuntimeStateMap(), {
          cwd,
          runningOnly,
          limit,
        });
        return jsonResponse({ items, nextCursor: null });
      }

      const entriesMatch = pathname.match(/^\/api\/sessions\/([^/]+)\/entries$/);
      if (entriesMatch && req.method === "GET") {
        const sessionId = decodeURIComponent(entriesMatch[1]);
        const afterIndexRaw = url.searchParams.get("afterIndex");
        const afterIndex = afterIndexRaw !== null ? Number(afterIndexRaw) : undefined;
        const limit = Number(url.searchParams.get("limit") || 100);
        const data = sessionStore.getEntries(sessionId, afterIndex, limit);
        if (!data) {
          return errorResponse("SESSION_NOT_FOUND", `Session ${sessionId} not found.`, 404);
        }
        return jsonResponse({
          sessionId,
          ...data,
          latestSeq: eventBuffer.getLatestSeq(),
        });
      }

      if (pathname === "/api/stats/summary" && req.method === "GET") {
        const range = url.searchParams.get("range") || "7d";
        try {
          const summary = await statsReader.querySummary(range);
          return jsonResponse(summary);
        } catch (err) {
          const msg = err instanceof Error ? err.message : String(err);
          return errorResponse("STATS_BUSY", msg, 503, true);
        }
      }

      return errorResponse("INVALID_PAYLOAD", `Route not found: ${pathname}`, 404);
    },

    websocket: {
      open(ws) {
        clients.add(ws);
        ws.send(
          JSON.stringify({
            epoch: eventBuffer.epoch,
            ts: new Date().toISOString(),
            type: "server.hello",
            payload: {
              epoch: eventBuffer.epoch,
              latestSeq: eventBuffer.getLatestSeq(),
              protocolVersion: PROTOCOL_VERSION,
            },
          } satisfies WsOutboundMessage),
        );
      },

      close(ws) {
        clients.delete(ws);
      },

      async message(ws, rawMessage) {
        let msg: WsInboundMessage;
        try {
          msg = JSON.parse(String(rawMessage)) as WsInboundMessage;
        } catch {
          ws.send(
            JSON.stringify({
              epoch: eventBuffer.epoch,
              ts: new Date().toISOString(),
              type: "server.error",
              payload: { code: "INVALID_PAYLOAD", message: "Malformed JSON.", retryable: false },
            }),
          );
          return;
        }

        const reply = (type: string, payload: Record<string, unknown>) => {
          ws.send(
            JSON.stringify({
              epoch: eventBuffer.epoch,
              ts: new Date().toISOString(),
              replyTo: msg.id,
              sessionId: msg.sessionId,
              type,
              payload,
            } satisfies WsOutboundMessage),
          );
        };

        try {
          switch (msg.type) {
            case "client.ping": {
              const lastSeq = typeof msg.payload?.lastSeq === "number" ? msg.payload.lastSeq : null;
              const clientEpoch = typeof msg.payload?.epoch === "string" ? msg.payload.epoch : null;
              reply("server.pong", { ts: new Date().toISOString() });
              if (lastSeq !== null) {
                const replay = eventBuffer.replayAfter(lastSeq, clientEpoch);
                if (replay.kind === "resync_required") {
                  reply("server.resync_required", {
                    reason: replay.reason,
                    latestSeq: replay.latestSeq,
                  });
                } else {
                  for (const ev of replay.events) {
                    ws.send(JSON.stringify(ev));
                  }
                }
              }
              break;
            }
            case "session.subscribe":
              if (msg.sessionId) ws.data.subscribedSessions.add(msg.sessionId);
              reply("server.ack", { ok: true });
              break;
            case "session.unsubscribe":
              if (msg.sessionId) ws.data.subscribedSessions.delete(msg.sessionId);
              reply("server.ack", { ok: true });
              break;
            case "session.create": {
              const cwd = typeof msg.payload?.cwd === "string" ? msg.payload.cwd : process.cwd();
              const modelRole = typeof msg.payload?.modelRole === "string" ? msg.payload.modelRole : "default";
              const tools = Array.isArray(msg.payload?.tools) ? (msg.payload.tools as string[]) : undefined;
              const initialPrompt =
                typeof msg.payload?.initialPrompt === "string" ? msg.payload.initialPrompt : undefined;
              const created = await rpcManager.create({ cwd, modelRole, tools, initialPrompt });
              ws.data.subscribedSessions.add(created.sessionId);
              reply("server.ack", { ok: true, data: { sessionId: created.sessionId } });
              break;
            }
            case "session.resume": {
              if (!msg.sessionId) throw new Error("Missing sessionId.");
              let sessionId = msg.sessionId;
              if (!rpcManager.isRunning(sessionId)) {
                const located = sessionStore.findSessionFile(sessionId);
                if (!located) {
                  throw Object.assign(new Error(`Session ${sessionId} not found on host.`), {
                    code: "SESSION_NOT_FOUND",
                  });
                }
                const cwd =
                  typeof msg.payload?.cwd === "string" && msg.payload.cwd
                    ? msg.payload.cwd
                    : located.cwd || process.cwd();
                const resumed = await rpcManager.resume({
                  sessionId,
                  sessionFile: located.filePath,
                  cwd,
                  modelRole: located.modelRole,
                });
                sessionId = resumed.sessionId;
              }
              ws.data.subscribedSessions.add(sessionId);
              reply("server.ack", { ok: true, data: { sessionId } });
              break;
            }
            case "session.set_model_role": {
              if (!msg.sessionId) throw new Error("Missing sessionId.");
              const role = typeof msg.payload?.role === "string" ? msg.payload.role : "";
              if (!role.trim()) {
                reply("server.error", {
                  code: "INVALID_PAYLOAD",
                  message: "Model role is empty.",
                  retryable: false,
                });
                break;
              }
              let sessionId = msg.sessionId;
              if (!rpcManager.isRunning(sessionId)) {
                const located = sessionStore.findSessionFile(sessionId);
                if (!located) {
                  throw Object.assign(new Error(`Session ${sessionId} not found on host.`), {
                    code: "SESSION_NOT_FOUND",
                  });
                }
                const resumed = await rpcManager.resume({
                  sessionId,
                  sessionFile: located.filePath,
                  cwd: located.cwd || process.cwd(),
                  modelRole: located.modelRole,
                });
                sessionId = resumed.sessionId;
                ws.data.subscribedSessions.add(sessionId);
              }
              const result = await rpcManager.setModelRole(sessionId, role);
              reply("server.ack", { ok: true, data: result });
              break;
            }
            case "session.prompt": {
              if (!msg.sessionId) throw new Error("Missing sessionId.");
              const text = typeof msg.payload?.text === "string" ? msg.payload.text : "";
              if (!text.trim()) {
                reply("server.error", {
                  code: "INVALID_PAYLOAD",
                  message: "Prompt text is empty.",
                  retryable: false,
                });
                break;
              }
              let sessionId = msg.sessionId;
              if (!rpcManager.isRunning(sessionId)) {
                const located = sessionStore.findSessionFile(sessionId);
                if (!located) {
                  throw Object.assign(new Error(`Session ${sessionId} not found on host.`), {
                    code: "SESSION_NOT_FOUND",
                  });
                }
                const resumed = await rpcManager.resume({
                  sessionId,
                  sessionFile: located.filePath,
                  cwd: located.cwd || process.cwd(),
                  modelRole: located.modelRole,
                });
                sessionId = resumed.sessionId;
                ws.data.subscribedSessions.add(sessionId);
              }
              await rpcManager.sendPrompt(sessionId, text);
              reply("server.ack", { ok: true });
              break;
            }
            case "session.abort":
              if (!msg.sessionId) throw new Error("Missing sessionId.");
              rpcManager.abort(msg.sessionId);
              reply("server.ack", { ok: true });
              break;
            case "session.respond":
              if (!msg.sessionId) throw new Error("Missing sessionId.");
              rpcManager.respond(msg.sessionId, {
                requestId: String(msg.payload?.requestId || ""),
                decision: typeof msg.payload?.decision === "string" ? msg.payload.decision : undefined,
                selectedOptions: Array.isArray(msg.payload?.selectedOptions)
                  ? (msg.payload.selectedOptions as string[])
                  : undefined,
                text: typeof msg.payload?.text === "string" ? msg.payload.text : undefined,
              });
              reply("server.ack", { ok: true });
              break;
            case "session.close":
              if (!msg.sessionId) throw new Error("Missing sessionId.");
              await rpcManager.close(msg.sessionId, Boolean(msg.payload?.force));
              reply("server.ack", { ok: true });
              break;
            default:
              reply("server.error", {
                code: "INVALID_PAYLOAD",
                message: `Unknown message type: ${String((msg as { type?: unknown }).type)}`,
                retryable: false,
              });
          }
        } catch (err) {
          const code = (err as { code?: string })?.code || "INTERNAL_ERROR";
          const message = err instanceof Error ? err.message : String(err);
          reply("server.error", { code, message, retryable: code === "OMP_RPC_EXITED" });
        }
      },
    },
  });

  console.log(`omp-bridge v0.1.0 listening on http://${host}:${port}`);
  if (tailscale.httpsUrl) {
    console.log(`Tailscale MagicDNS detected: ${tailscale.httpsUrl}`);
  } else {
    console.log(`Tip: install & sign in to Tailscale, then run: tailscale serve --bg --https=443 http://${host}:${port}`);
  }

  const shutdown = async () => {
    console.log("Shutting down omp-bridge...");
    await rpcManager.shutdownAll();
    server.stop(true);
    process.exit(0);
  };
  process.on("SIGINT", shutdown);
  process.on("SIGTERM", shutdown);
}
