import { existsSync, readFileSync } from "node:fs";
import { getConfigPath } from "../platform/paths.ts";

export interface ConfiguredModelRole {
  role: string;
  model: string;
}

function stripYamlScalar(raw: string): string {
  let value = raw.trim();
  // Drop trailing comments outside quotes.
  if (!value.startsWith('"') && !value.startsWith("'")) {
    const comment = value.indexOf(" #");
    if (comment >= 0) value = value.slice(0, comment).trim();
  }
  if (
    (value.startsWith('"') && value.endsWith('"')) ||
    (value.startsWith("'") && value.endsWith("'"))
  ) {
    value = value.slice(1, -1).trim();
  }
  return value;
}

/**
 * Reads `modelRoles` from `~/.omp/agent/config.yml` without pulling in a YAML dependency.
 * The block is a flat string map (`modelRoles:\n  default: provider/model`), which is all
 * the bridge needs to expose model-role choices and resolve provider/model fallbacks.
 */
export function readConfiguredModelRoles(): ConfiguredModelRole[] {
  const configPath = getConfigPath();
  if (!existsSync(configPath)) return [];
  let text: string;
  try {
    text = readFileSync(configPath, "utf8");
  } catch {
    return [];
  }

  const roles: ConfiguredModelRole[] = [];
  const seen = new Set<string>();
  let inBlock = false;
  let blockIndent = 0;
  for (const rawLine of text.split(/\r?\n/)) {
    const line = rawLine.replace(/\t/g, "  ");
    if (!line.trim() || line.trim().startsWith("#")) continue;
    const indent = line.length - line.trimStart().length;

    if (!inBlock) {
      const header = line.match(/^(\s*)modelRoles\s*:\s*(?:#.*)?$/);
      if (!header) continue;
      inBlock = true;
      blockIndent = header[1]!.length;
      continue;
    }

    if (indent <= blockIndent) break;
    const match = line.trim().match(/^([A-Za-z0-9_-]+)\s*:\s*(.*)$/);
    if (!match) continue;
    const role = match[1]!;
    const model = stripYamlScalar(match[2] ?? "");
    if (!model || seen.has(role)) continue;
    seen.add(role);
    roles.push({ role, model });
  }

  // Ensure `default` is always present and listed first; omp falls back to the active
  // default model even when config.yml has no explicit modelRoles entry.
  const defaultEntry = roles.find((entry) => entry.role === "default");
  const ordered = defaultEntry
    ? [defaultEntry, ...roles.filter((entry) => entry.role !== "default")]
    : [{ role: "default", model: "" }, ...roles];
  return ordered;
}

export function getConfiguredModelRolesMap(): Record<string, string> {
  const map: Record<string, string> = {};
  for (const { role, model } of readConfiguredModelRoles()) {
    map[role] = model;
  }
  return map;
}
