import { randomBytes } from "node:crypto";
import type { WsOutboundMessage } from "../types.ts";

export type ReplayResult =
  | { kind: "replay"; events: WsOutboundMessage[] }
  | { kind: "resync_required"; reason: "buffer_overflow" | "epoch_changed"; latestSeq: number };

export class EventBuffer {
  readonly epoch: string;
  private latestSeq = 0;
  private buffer: WsOutboundMessage[] = [];

  constructor(private readonly maxSize = 2000) {
    this.epoch = `ep_${randomBytes(4).toString("hex")}`;
  }

  getLatestSeq(): number {
    return this.latestSeq;
  }

  append(event: Omit<WsOutboundMessage, "seq" | "epoch" | "ts">): WsOutboundMessage {
    const seq = ++this.latestSeq;
    const envelope: WsOutboundMessage = {
      ...event,
      seq,
      epoch: this.epoch,
      ts: new Date().toISOString(),
    };
    this.buffer.push(envelope);
    if (this.buffer.length > this.maxSize) {
      this.buffer.shift();
    }
    return envelope;
  }

  replayAfter(lastSeq: number, clientEpoch?: string | null): ReplayResult {
    if (clientEpoch && clientEpoch !== this.epoch) {
      return { kind: "resync_required", reason: "epoch_changed", latestSeq: this.latestSeq };
    }
    if (lastSeq >= this.latestSeq) {
      return { kind: "replay", events: [] };
    }
    const oldestSeq = this.buffer.length > 0 ? (this.buffer[0].seq ?? 1) : this.latestSeq + 1;
    if (lastSeq + 1 < oldestSeq) {
      return { kind: "resync_required", reason: "buffer_overflow", latestSeq: this.latestSeq };
    }
    return {
      kind: "replay",
      events: this.buffer.filter((e) => (e.seq ?? 0) > lastSeq),
    };
  }
}
