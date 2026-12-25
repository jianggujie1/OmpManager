import { findTailscaleBinary } from "./paths.ts";

export interface TailscaleInfo {
  available: boolean;
  dnsName: string | null;
  httpsUrl: string | null;
}

export async function detectTailscaleInfo(): Promise<TailscaleInfo> {
  const bin = findTailscaleBinary();
  if (!bin) {
    return { available: false, dnsName: null, httpsUrl: null };
  }
  try {
    const proc = Bun.spawn([bin, "status", "--json"], {
      stdout: "pipe",
      stderr: "ignore",
    });
    const text = await new Response(proc.stdout).text();
    const code = await proc.exited;
    if (code !== 0 || !text.trim()) {
      return { available: false, dnsName: null, httpsUrl: null };
    }
    const parsed = JSON.parse(text) as { Self?: { DNSName?: string } };
    const rawDns = parsed?.Self?.DNSName?.trim();
    if (!rawDns) {
      return { available: true, dnsName: null, httpsUrl: null };
    }
    const dnsName = rawDns.replace(/\.$/, "");
    return {
      available: true,
      dnsName,
      httpsUrl: `https://${dnsName}`,
    };
  } catch {
    return { available: false, dnsName: null, httpsUrl: null };
  }
}
