import { Database } from "bun:sqlite";
import { existsSync } from "node:fs";
import { getStatsDbPath } from "../platform/paths.ts";

export interface StatsSummary {
  range: string;
  available: boolean;
  totalSessions: number;
  totalInputTokens: number;
  totalOutputTokens: number;
  estimatedCostUsd: number;
  byModel: Array<{
    model: string;
    inputTokens: number;
    outputTokens: number;
    estimatedCostUsd: number;
  }>;
}

function rangeToCutoffMs(range: string): number {
  const now = Date.now();
  switch (range) {
    case "24h":
      return now - 24 * 60 * 60 * 1000;
    case "30d":
      return now - 30 * 24 * 60 * 60 * 1000;
    case "all":
      return 0;
    case "7d":
    default:
      return now - 7 * 24 * 60 * 60 * 1000;
  }
}

async function sleep(ms: number): Promise<void> {
  await new Promise((resolve) => setTimeout(resolve, ms));
}

export class StatsReader {
  private dbPath = getStatsDbPath();

  async querySummary(range = "7d"): Promise<StatsSummary> {
    const empty: StatsSummary = {
      range,
      available: false,
      totalSessions: 0,
      totalInputTokens: 0,
      totalOutputTokens: 0,
      estimatedCostUsd: 0,
      byModel: [],
    };
    if (!existsSync(this.dbPath)) {
      return empty;
    }

    // Retry briefly for Windows SQLite locking (SQLITE_BUSY).
    for (let attempt = 0; attempt < 3; attempt++) {
      let db: Database | null = null;
      try {
        db = new Database(this.dbPath, { readonly: true });
        const tables = db
          .query("SELECT name FROM sqlite_master WHERE type = 'table'")
          .all() as Array<{ name: string }>;
        const tableNames = new Set(tables.map((t) => t.name));

        // Conservative table detection so version drift degrades gracefully.
        const target = ["messages", "usage", "turns", "requests"].find((n) => tableNames.has(n));
        if (!target) {
          return { ...empty, available: true };
        }

        const cols = db.query(`PRAGMA table_info(${target})`).all() as Array<{ name: string }>;
        const colNames = new Set(cols.map((c) => c.name));
        const hasModel = colNames.has("model");
        const hasIn = colNames.has("input_tokens");
        const hasOut = colNames.has("output_tokens");
        const hasCost = colNames.has("cost") || colNames.has("cost_usd");
        const costCol = colNames.has("cost_usd") ? "cost_usd" : "cost";
        const tsCol = colNames.has("timestamp") ? "timestamp" : colNames.has("created_at") ? "created_at" : null;

        if (!hasIn && !hasOut) {
          return { ...empty, available: true };
        }

        const cutoffMs = rangeToCutoffMs(range);
        const where = tsCol && cutoffMs > 0 ? `WHERE ${tsCol} >= ?` : "";
        const params = where ? [cutoffMs] : [];

        const row = db
          .query(
            `SELECT COUNT(*) AS cnt,
                    COALESCE(SUM(${hasIn ? "input_tokens" : "0"}), 0) AS input_tokens,
                    COALESCE(SUM(${hasOut ? "output_tokens" : "0"}), 0) AS output_tokens,
                    COALESCE(SUM(${hasCost ? costCol : "0"}), 0) AS cost_usd
             FROM ${target} ${where}`,
          )
          .get(...params) as { cnt: number; input_tokens: number; output_tokens: number; cost_usd: number } | null;

        const byModel = hasModel
          ? (db
              .query(
                `SELECT COALESCE(model, 'unknown') AS model,
                        COALESCE(SUM(${hasIn ? "input_tokens" : "0"}), 0) AS inputTokens,
                        COALESCE(SUM(${hasOut ? "output_tokens" : "0"}), 0) AS outputTokens,
                        COALESCE(SUM(${hasCost ? costCol : "0"}), 0) AS estimatedCostUsd
                 FROM ${target} ${where}
                 GROUP BY model
                 ORDER BY estimatedCostUsd DESC`,
              )
              .all(...params) as StatsSummary["byModel"])
          : [];

        return {
          range,
          available: true,
          totalSessions: Number(row?.cnt ?? 0),
          totalInputTokens: Number(row?.input_tokens ?? 0),
          totalOutputTokens: Number(row?.output_tokens ?? 0),
          estimatedCostUsd: Number(row?.cost_usd ?? 0),
          byModel,
        };
      } catch (err) {
        const msg = err instanceof Error ? err.message : String(err);
        if (msg.includes("SQLITE_BUSY") && attempt < 2) {
          await sleep(60 * (attempt + 1));
          continue;
        }
        throw err;
      } finally {
        db?.close();
      }
    }
    return empty;
  }
}
