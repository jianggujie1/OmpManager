import os from "node:os";
import qrcode from "qrcode-terminal";
import { AuthStore } from "./core/auth.ts";
import { startBridgeServer } from "./index.ts";
import { findOmpBinary, getBridgeStatePath, getSessionsDir, getStatsDbPath } from "./platform/paths.ts";
import { probeOmpVersion } from "./platform/process.ts";
import { installService, uninstallService } from "./platform/service.ts";
import { detectTailscaleInfo } from "./platform/tailscale.ts";

const [, , command = "start", subcommand] = process.argv;

async function main() {
  switch (command) {
    case "start":
      await startBridgeServer();
      break;

    case "pair": {
      const auth = new AuthStore();
      const { code, expiresAt } = auth.issuePairCode();
      const tailscale = await detectTailscaleInfo();
      const payload = {
        v: 1,
        baseUrl: tailscale.httpsUrl || "http://127.0.0.1:8787",
        pairCode: code,
        expiresAt,
        hostname: os.hostname(),
        os: process.platform,
      };
      const compact = JSON.stringify(payload);
      console.log("Scan this QR code with the omp_remote app (valid for 10 minutes):\n");
      qrcode.generate(compact, { small: true }, (qr: string) => {
        console.log(qr);
      });
      console.log("Or paste this payload manually:");
      console.log(JSON.stringify(payload, null, 2));
      break;
    }

    case "status": {
      const ompBin = findOmpBinary();
      const ompVersion = await probeOmpVersion(ompBin);
      const tailscale = await detectTailscaleInfo();
      console.log(
        JSON.stringify(
          {
            os: process.platform,
            arch: process.arch,
            hostname: os.hostname(),
            ompBinary: ompBin,
            ompVersion,
            sessionsDir: getSessionsDir(),
            statsDb: getStatsDbPath(),
            stateFile: getBridgeStatePath(),
            tailscale,
          },
          null,
          2,
        ),
      );
      break;
    }

    case "devices": {
      const auth = new AuthStore();
      if (subcommand === "revoke") {
        const targetId = process.argv[4];
        if (!targetId) {
          console.error("Usage: omp-bridge devices revoke <deviceId>");
          process.exit(1);
        }
        const ok = auth.revokeDevice(targetId);
        console.log(ok ? `Revoked device ${targetId}` : `Device not found: ${targetId}`);
      } else {
        console.log(JSON.stringify(auth.listDevices(), null, 2));
      }
      break;
    }

    case "service": {
      if (subcommand === "install") {
        console.log(await installService());
      } else if (subcommand === "uninstall") {
        console.log(await uninstallService());
      } else {
        console.error("Usage: omp-bridge service <install|uninstall>");
        process.exit(1);
      }
      break;
    }

    default:
      console.log(`omp-bridge CLI

Commands:
  start                Start the HTTP + WebSocket bridge server (127.0.0.1:8787)
  pair                 Issue a one-time pairing code and print a scannable QR code + JSON payload
  status               Inspect host OS, omp binary, paths, and Tailscale status
  devices              List paired devices
  devices revoke <id>  Revoke a paired device token
  service install      Register autostart daemon (Win11 / macOS / Linux)
  service uninstall    Remove autostart daemon
`);
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
