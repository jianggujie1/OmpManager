import { existsSync } from "node:fs";
import os from "node:os";
import path from "node:path";

export function getHomeDir(): string {
  return os.homedir();
}

export function getOmpDir(): string {
  return process.env.OMP_HOME || path.join(getHomeDir(), ".omp");
}

export function getSessionsDir(): string {
  return path.join(getOmpDir(), "agent", "sessions");
}

export function getStatsDbPath(): string {
  return path.join(getOmpDir(), "stats.db");
}

export function getBlobsDir(): string {
  return path.join(getOmpDir(), "agent", "blobs");
}

export function getConfigPath(): string {
  return path.join(getOmpDir(), "agent", "config.yml");
}

export function getBridgeDataDir(): string {
  if (process.env.OMP_BRIDGE_DATA_DIR) {
    return process.env.OMP_BRIDGE_DATA_DIR;
  }
  const home = getHomeDir();
  if (process.platform === "win32") {
    return path.join(process.env.LOCALAPPDATA || path.join(home, "AppData", "Local"), "omp-bridge");
  }
  if (process.platform === "darwin") {
    return path.join(home, "Library", "Application Support", "omp-bridge");
  }
  return path.join(process.env.XDG_STATE_HOME || path.join(home, ".local", "state"), "omp-bridge");
}

export function getBridgeStatePath(): string {
  return path.join(getBridgeDataDir(), "state.json");
}

export function getBridgeLogPath(): string {
  return path.join(getBridgeDataDir(), "bridge.log");
}

export function findOmpBinary(): string | null {
  if (process.env.OMP_BIN && existsSync(process.env.OMP_BIN)) {
    return process.env.OMP_BIN;
  }
  const fromPath = Bun.which("omp");
  if (fromPath) return fromPath;

  const home = getHomeDir();
  const candidates: string[] =
    process.platform === "win32"
      ? [
          path.join(home, ".local", "bin", "omp.exe"),
          path.join(home, ".bun", "bin", "omp.exe"),
          path.join(home, ".bun", "bin", "omp.cmd"),
          path.join(process.env.LOCALAPPDATA || "", "omp", "omp.exe"),
        ]
      : [
          path.join(home, ".local", "bin", "omp"),
          path.join(home, ".bun", "bin", "omp"),
          "/opt/homebrew/bin/omp",
          "/usr/local/bin/omp",
        ];

  for (const candidate of candidates) {
    if (candidate && existsSync(candidate)) {
      return candidate;
    }
  }
  return null;
}

export function findTailscaleBinary(): string | null {
  const fromPath = Bun.which("tailscale");
  if (fromPath) return fromPath;

  const candidates: string[] =
    process.platform === "win32"
      ? ["C:\\Program Files\\Tailscale\\tailscale.exe"]
      : process.platform === "darwin"
        ? [
            "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
            "/opt/homebrew/bin/tailscale",
            "/usr/local/bin/tailscale",
          ]
        : ["/usr/bin/tailscale", "/usr/local/bin/tailscale"];

  for (const candidate of candidates) {
    if (existsSync(candidate)) {
      return candidate;
    }
  }
  return null;
}

export function getRecommendedPathEnv(): string {
  const home = getHomeDir();
  const sep = path.delimiter;
  const current = process.env.PATH || "";
  const extra =
    process.platform === "win32"
      ? [path.join(home, ".local", "bin"), path.join(home, ".bun", "bin")]
      : [
          path.join(home, ".local", "bin"),
          path.join(home, ".bun", "bin"),
          "/opt/homebrew/bin",
          "/usr/local/bin",
          "/usr/bin",
          "/bin",
          "/usr/sbin",
          "/sbin",
        ];
  const merged = new Set([...extra, ...current.split(sep).filter(Boolean)]);
  return Array.from(merged).join(sep);
}
