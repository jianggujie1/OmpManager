import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { getBridgeDataDir, getBridgeStatePath } from "../platform/paths.ts";
import type { BridgeStateFile, PairedDevice } from "../types.ts";

const PAIR_CODE_TTL_MS = 10 * 60 * 1000;
const MAX_PAIR_ATTEMPTS = 5;

function sha256(value: string): string {
  return createHash("sha256").update(value, "utf8").digest("hex");
}

function generateId(prefix: string): string {
  return `${prefix}_${randomBytes(8).toString("hex")}`;
}

function generateHumanPairCode(): string {
  const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  const bytes = randomBytes(8);
  let raw = "";
  for (let i = 0; i < 8; i++) {
    raw += alphabet[bytes[i] % alphabet.length];
  }
  return `${raw.slice(0, 4)}-${raw.slice(4)}`;
}

export class AuthStore {
  private statePath = getBridgeStatePath();

  private readState(): BridgeStateFile {
    if (!existsSync(this.statePath)) {
      const initial: BridgeStateFile = {
        hostId: generateId("host"),
        devices: [],
        activePairCode: null,
      };
      this.writeState(initial);
      return initial;
    }
    return JSON.parse(readFileSync(this.statePath, "utf8")) as BridgeStateFile;
  }

  private writeState(state: BridgeStateFile): void {
    mkdirSync(getBridgeDataDir(), { recursive: true });
    writeFileSync(this.statePath, JSON.stringify(state, null, 2), { encoding: "utf8", mode: 0o600 });
  }

  getHostId(): string {
    return this.readState().hostId;
  }

  issuePairCode(): { code: string; expiresAt: string } {
    const state = this.readState();
    const code = generateHumanPairCode();
    const expiresAt = new Date(Date.now() + PAIR_CODE_TTL_MS).toISOString();
    state.activePairCode = { code, expiresAt, attempts: 0 };
    this.writeState(state);
    return { code, expiresAt };
  }

  exchangePairCode(
    inputCode: string,
    deviceName: string,
    platform: string,
  ): { ok: true; deviceId: string; token: string } | { ok: false; reason: "invalid" | "rate_limited" } {
    const state = this.readState();
    const active = state.activePairCode;
    if (!active) {
      return { ok: false, reason: "invalid" };
    }
    if (Date.now() > Date.parse(active.expiresAt)) {
      state.activePairCode = null;
      this.writeState(state);
      return { ok: false, reason: "invalid" };
    }
    if (active.attempts >= MAX_PAIR_ATTEMPTS) {
      return { ok: false, reason: "rate_limited" };
    }

    const normalized = inputCode.trim().toUpperCase();
    const expected = Buffer.from(active.code, "utf8");
    const actual = Buffer.from(normalized, "utf8");
    const matches = expected.length === actual.length && timingSafeEqual(expected, actual);

    if (!matches) {
      active.attempts += 1;
      if (active.attempts >= MAX_PAIR_ATTEMPTS) {
        state.activePairCode = null;
      }
      this.writeState(state);
      return { ok: false, reason: active.attempts >= MAX_PAIR_ATTEMPTS ? "rate_limited" : "invalid" };
    }

    const token = `ompb_live_${randomBytes(24).toString("base64url")}`;
    const now = new Date().toISOString();
    const device: PairedDevice = {
      deviceId: generateId("dev"),
      deviceName: deviceName.trim().slice(0, 80) || "Unnamed Device",
      platform: platform.trim().slice(0, 32) || "unknown",
      tokenHash: sha256(token),
      createdAt: now,
      lastSeenAt: now,
    };

    state.devices.push(device);
    state.activePairCode = null; // One-time pair code.
    this.writeState(state);
    return { ok: true, deviceId: device.deviceId, token };
  }

  verifyToken(token: string | null | undefined): PairedDevice | null {
    if (!token) return null;
    const state = this.readState();
    const hash = sha256(token);
    const match = state.devices.find((d) => d.tokenHash === hash);
    if (!match) return null;
    match.lastSeenAt = new Date().toISOString();
    this.writeState(state);
    return match;
  }

  listDevices(): Array<Omit<PairedDevice, "tokenHash">> {
    return this.readState().devices.map(({ tokenHash: _, ...rest }) => rest);
  }

  revokeDevice(deviceId: string): boolean {
    const state = this.readState();
    const before = state.devices.length;
    state.devices = state.devices.filter((d) => d.deviceId !== deviceId);
    if (state.devices.length !== before) {
      this.writeState(state);
      return true;
    }
    return false;
  }
}
