#!/usr/bin/env node
// SubagentStop pentru agenții care scriu cod. Îl ține pe agent la lucru dacă:
//  1. lipsește raportul obligatoriu („## Raport” cu secțiunile cerute), sau
//  2. BudgetCore a fost modificat și `swift test` pică (doar dacă Swift e instalat).
// Usage: node verify.mjs [--tests]
import { readFileSync } from "node:fs";
import { execSync, spawnSync } from "node:child_process";

let input = {};
try { input = JSON.parse(readFileSync(0, "utf8") || "{}"); } catch { process.exit(0); }
if (input.stop_hook_active) process.exit(0); // evită bucle infinite

const cwd = process.env.CLAUDE_PROJECT_DIR || process.cwd();
const keepWorking = (reason) => {
  process.stdout.write(JSON.stringify({ decision: "block", reason }));
  process.exit(0);
};

// 1. Contractul de raport
const msg = String(input.last_assistant_message || "");
const required = ["## Raport", "Fișiere", "Teste", "Riscuri", "Handoff"];
const missing = required.filter((s) => !msg.includes(s));
if (msg && missing.length) {
  keepWorking(`Raportul final nu respectă contractul (lipsesc: ${missing.join(", ")}). ` +
    `Termină cu secțiunea „## Raport” conform definiției tale de agent.`);
}

// 2. Testele BudgetCore, dacă s-a atins pachetul și există toolchain
if (process.argv.includes("--tests")) {
  let changed = "";
  try { changed = execSync("git status --porcelain -- Packages/BudgetCore", { cwd, encoding: "utf8" }); } catch {}
  const hasSwift = spawnSync("swift", ["--version"], { encoding: "utf8" }).status === 0;
  if (changed.trim() && hasSwift) {
    const r = spawnSync("swift", ["test", "--package-path", "Packages/BudgetCore"], { cwd, encoding: "utf8", timeout: 600_000 });
    if (r.status !== 0) {
      const tail = (r.stdout + r.stderr).split("\n").filter((l) => /error|failed|✘/i.test(l)).slice(-25).join("\n");
      keepWorking(`swift test pe BudgetCore pică. Repară înainte să termini:\n${tail}`);
    }
  }
}
process.exit(0);
