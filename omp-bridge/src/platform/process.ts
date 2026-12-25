import type { Subprocess } from "bun";
import { getRecommendedPathEnv } from "./paths.ts";

export interface SpawnOmpOptions {
  binary: string;
  cwd: string;
  args: string[];
}

export type OmpRpcProcess = Subprocess<"pipe", "pipe", "pipe">;

export function spawnOmpRpc(opts: SpawnOmpOptions): OmpRpcProcess {
  const isPosix = process.platform !== "win32";
  return Bun.spawn([opts.binary, ...opts.args], {
    cwd: opts.cwd,
    stdin: "pipe",
    stdout: "pipe",
    stderr: "pipe",
    // Enable detached process group on POSIX so killing -pid cleans up LSP/DAP children.
    ...(isPosix ? { detached: true } : {}),
    env: {
      ...process.env,
      PATH: getRecommendedPathEnv(),
      PYTHONUTF8: "1",
      NO_COLOR: "1",
    },
  });
}

export async function killProcessTree(pid: number, force = false): Promise<void> {
  if (!pid || pid <= 0) return;

  if (process.platform === "win32") {
    try {
      const killer = Bun.spawn(["taskkill", "/PID", String(pid), "/T", ...(force ? ["/F"] : ["/F"])], {
        stdout: "ignore",
        stderr: "ignore",
      });
      await killer.exited;
    } catch {
      try {
        process.kill(pid, "SIGKILL");
      } catch {
        // Process already exited.
      }
    }
    return;
  }

  const signal = force ? "SIGKILL" : "SIGTERM";
  try {
    // Negative PID sends signal to the entire process group on macOS/Linux.
    process.kill(-pid, signal);
  } catch {
    try {
      process.kill(pid, signal);
    } catch {
      // Process already exited.
    }
  }
}

export async function probeOmpVersion(binary: string | null): Promise<string> {
  if (!binary) return "missing";
  try {
    const proc = Bun.spawn([binary, "--version"], {
      stdout: "pipe",
      stderr: "pipe",
      env: { ...process.env, PATH: getRecommendedPathEnv() },
    });
    const out = await new Response(proc.stdout).text();
    const err = await new Response(proc.stderr).text();
    await proc.exited;
    const line = (out || err).trim().split(/\r?\n/)[0];
    return line || "unknown";
  } catch {
    return "unknown";
  }
}
