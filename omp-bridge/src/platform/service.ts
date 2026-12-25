import { mkdirSync, unlinkSync, writeFileSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import { getBridgeDataDir, getBridgeLogPath, getRecommendedPathEnv } from "./paths.ts";

const SERVICE_LABEL = "com.omp-bridge";
const WIN_TASK_NAME = "OmpBridge";

function getStartCommand(): { command: string; args: string[] } {
  const execPath = process.execPath;
  const entry = path.resolve(import.meta.dir, "..", "cli.ts");
  // When compiled as a standalone Bun binary, process.execPath IS omp-bridge.
  const isStandalone = !path.basename(execPath).toLowerCase().startsWith("bun");
  if (isStandalone) {
    return { command: execPath, args: ["start"] };
  }
  return { command: execPath, args: [entry, "start"] };
}

export async function installService(): Promise<string> {
  mkdirSync(getBridgeDataDir(), { recursive: true });
  const { command, args } = getStartCommand();
  const pathEnv = getRecommendedPathEnv();
  const logPath = getBridgeLogPath();

  if (process.platform === "darwin") {
    const plistDir = path.join(os.homedir(), "Library", "LaunchAgents");
    mkdirSync(plistDir, { recursive: true });
    const plistPath = path.join(plistDir, `${SERVICE_LABEL}.plist`);
    const programArgs = [command, ...args].map((s) => `      <string>${escapeXml(s)}</string>`).join("\n");
    const plist = `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
  <dict>
    <key>Label</key>
    <string>${SERVICE_LABEL}</string>
    <key>ProgramArguments</key>
    <array>
${programArgs}
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>EnvironmentVariables</key>
    <dict>
      <key>HOME</key>
      <string>${escapeXml(os.homedir())}</string>
      <key>PATH</key>
      <string>${escapeXml(pathEnv)}</string>
    </dict>
    <key>StandardOutPath</key>
    <string>${escapeXml(logPath)}</string>
    <key>StandardErrorPath</key>
    <string>${escapeXml(logPath)}</string>
  </dict>
</plist>
`;
    writeFileSync(plistPath, plist, "utf8");
    const load = Bun.spawn(["launchctl", "load", "-w", plistPath], { stdout: "inherit", stderr: "inherit" });
    await load.exited;
    return `Installed macOS LaunchAgent: ${plistPath}`;
  }

  if (process.platform === "linux") {
    const unitDir = path.join(os.homedir(), ".config", "systemd", "user");
    mkdirSync(unitDir, { recursive: true });
    const unitPath = path.join(unitDir, "omp-bridge.service");
    const execStart = [command, ...args].map(quoteSystemd).join(" ");
    const unit = `[Unit]
Description=omp-bridge daemon for oh-my-pi remote control
After=network-online.target

[Service]
Type=simple
ExecStart=${execStart}
Environment="PATH=${pathEnv}"
Environment="HOME=${os.homedir()}"
Restart=always
RestartSec=3

[Install]
WantedBy=default.target
`;
    writeFileSync(unitPath, unit, "utf8");
    await Bun.spawn(["systemctl", "--user", "daemon-reload"], { stdout: "inherit", stderr: "inherit" }).exited;
    await Bun.spawn(["systemctl", "--user", "enable", "--now", "omp-bridge.service"], {
      stdout: "inherit",
      stderr: "inherit",
    }).exited;
    return `Installed Linux systemd user service: ${unitPath}\nTip: run 'loginctl enable-linger $USER' so it survives logout.`;
  }

  if (process.platform === "win32") {
    const tr = [command, ...args].map((s) => `"${s}"`).join(" ");
    const proc = Bun.spawn(
      ["schtasks", "/Create", "/TN", WIN_TASK_NAME, "/SC", "ONLOGON", "/RL", "LIMITED", "/F", "/TR", tr],
      { stdout: "inherit", stderr: "inherit" },
    );
    const code = await proc.exited;
    if (code !== 0) {
      throw new Error(`schtasks failed with exit code ${code}`);
    }
    return `Installed Windows Scheduled Task "${WIN_TASK_NAME}" (runs at logon for current user).`;
  }

  throw new Error(`Unsupported platform: ${process.platform}`);
}

export async function uninstallService(): Promise<string> {
  if (process.platform === "darwin") {
    const plistPath = path.join(os.homedir(), "Library", "LaunchAgents", `${SERVICE_LABEL}.plist`);
    await Bun.spawn(["launchctl", "unload", "-w", plistPath], { stdout: "ignore", stderr: "ignore" }).exited;
    try {
      unlinkSync(plistPath);
    } catch {
      // Ignore missing file.
    }
    return `Removed macOS LaunchAgent: ${plistPath}`;
  }

  if (process.platform === "linux") {
    const unitPath = path.join(os.homedir(), ".config", "systemd", "user", "omp-bridge.service");
    await Bun.spawn(["systemctl", "--user", "disable", "--now", "omp-bridge.service"], {
      stdout: "ignore",
      stderr: "ignore",
    }).exited;
    try {
      unlinkSync(unitPath);
    } catch {
      // Ignore missing file.
    }
    await Bun.spawn(["systemctl", "--user", "daemon-reload"], { stdout: "ignore", stderr: "ignore" }).exited;
    return `Removed Linux systemd user service: ${unitPath}`;
  }

  if (process.platform === "win32") {
    await Bun.spawn(["schtasks", "/Delete", "/TN", WIN_TASK_NAME, "/F"], {
      stdout: "inherit",
      stderr: "inherit",
    }).exited;
    return `Removed Windows Scheduled Task "${WIN_TASK_NAME}".`;
  }

  throw new Error(`Unsupported platform: ${process.platform}`);
}

function escapeXml(value: string): string {
  return value
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

function quoteSystemd(value: string): string {
  return value.includes(" ") ? `"${value.replaceAll('"', '\\"')}"` : value;
}
