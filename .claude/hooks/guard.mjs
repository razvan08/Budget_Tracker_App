#!/usr/bin/env node
// Guard-uri PreToolUse. Usage (din settings.json / frontmatter agent):
//   node guard.mjs privacy            — fără rețea/analytics în codul app
//   node guard.mjs frozen             — fișiere/literali înghețați (bundle ID, App Group, scheme lansate)
//   node guard.mjs datafiles          — fără date reale (DB, poze bonuri) scrise în repo
//   node guard.mjs bash               — comenzi shell periculoase
//   node guard.mjs scope "<glob>" ... — agentul are voie să scrie doar în aceste căi
// Blochează cu exit 2 + mesaj pe stderr (mesajul ajunge la Claude ca feedback).
import { readFileSync } from "node:fs";
import { execSync } from "node:child_process";
import { join } from "node:path";
import {
  projectDir, relPath, matchesAny, privacyViolations, fixtureBrandViolations, isForbiddenDataFile, loadFrozen,
} from "./rules.mjs";

const [mode, ...args] = process.argv.slice(2);
let input = {};
try { input = JSON.parse(readFileSync(0, "utf8") || "{}"); } catch { process.exit(0); }

const tool = input.tool_name || "";
const ti = input.tool_input || {};

function block(msg) {
  process.stderr.write(`[guard:${mode}] BLOCAT — ${msg}\n`);
  process.exit(2);
}

/** Textul nou pe care unealta îl scrie (Write/Edit/MultiEdit). */
function newText() {
  if (typeof ti.content === "string") return ti.content;
  if (typeof ti.new_string === "string") return ti.new_string;
  if (Array.isArray(ti.edits)) return ti.edits.map((e) => e.new_string || "").join("\n");
  return "";
}
function oldText() {
  if (typeof ti.old_string === "string") return ti.old_string;
  if (Array.isArray(ti.edits)) return ti.edits.map((e) => e.old_string || "").join("\n");
  return null;
}
const filePath = relPath(ti.file_path || ti.notebook_path || "");
const isWriteTool = /^(Write|Edit|MultiEdit|NotebookEdit)$/.test(tool);

switch (mode) {
  case "privacy": {
    if (!isWriteTool) break;
    const v = privacyViolations(filePath, newText());
    if (v.length) block(`${filePath}: ${v.join("; ")}. Aplicația e 100% locală (CLAUDE.md regula 1–2). ` +
      `Dacă e cu adevărat necesar, oprește-te și cere aprobarea utilizatorului prin orchestrator.`);
    let existing = "";
    try { existing = readFileSync(join(projectDir(), filePath), "utf8"); } catch { existing = ""; }
    const f = fixtureBrandViolations(filePath, newText(), existing);
    if (f.length) block(`${filePath}: ${f.join("; ")}. Fixtures doar sintetice (CLAUDE.md regula 4). ` +
      `Excepție doar cu marcaj explicit în fișier: // fixtures: mărci reale permise — <motiv>.`);
    break;
  }
  case "datafiles": {
    if (!isWriteTool) break;
    if (isForbiddenDataFile(filePath)) block(`${filePath} arată a date reale (DB/poză). Folosește fixtures sintetice în **/Fixtures/Synthetic/.`);
    break;
  }
  case "frozen": {
    if (!isWriteTool) break;
    const { files, literals } = loadFrozen();
    if (matchesAny(filePath, files)) {
      block(`${filePath} e înghețat (.claude/frozen.txt) — e o schemă/fișier deja lansat. ` +
        `Creează o versiune nouă (ex. SchemaV(N+1) + etapă de migrare) în loc să-l modifici.`);
    }
    for (const { path, text } of literals.filter((l) => l.path === filePath)) {
      const before = oldText();
      const after = newText();
      const removed = before === null ? !after.includes(text) : before.includes(text) && !after.includes(text);
      if (removed) block(`${filePath}: „${text}” e înghețat (schimbarea lui = aplicație nouă = date pierdute pe telefon).`);
    }
    break;
  }
  case "bash": {
    const cmd = String(ti.command || "");
    const rules = [
      [/git\s+push\b[^\n]*(\s--force\b|\s-f\b|\s--force-with-lease\b)/, "push --force"],
      [/git\s+push\b[^\n]*\s(--delete\b|:refs\/)/, "ștergere de ref remote"],
      [/git\s+tag\s+(-d|--delete)\b/, "ștergere de tag (release-urile sunt imutabile)"],
      [/git\s+branch\s+-D\s+main\b|git\s+push\b[^\n]*\bmain\s*:\s*main/, "operații distructive pe main"],
      [/git\s+reset\s+--hard\b/, "git reset --hard (pierdere de muncă)"],
      [/--no-verify\b/, "--no-verify (ocolire hook-uri)"],
      [/\brm\s+-[a-zA-Z]*r[a-zA-Z]*f?\s+(\/|~|\.\s|\.$|\*|\.\.)/, "rm -rf pe o cale periculoasă"],
      [/\bRemove-Item\b[^\n]*-Recurse[^\n]*\s(\\|\/|C:|D:)\s/i, "Remove-Item recursiv pe o cale periculoasă"],
      [/gh\s+release\s+delete\b|gh\s+repo\s+(delete|edit\s[^\n]*--visibility)/, "ștergere release / schimbare repo (decizie a utilizatorului)"],
      [/\bcurl\b[^\n]*\|\s*(sh|bash)\b/, "curl | sh (cod neverificat)"],
    ];
    for (const [re, why] of rules) if (re.test(cmd)) block(`${why}. Comandă: ${cmd.slice(0, 200)}`);
    if (/\bgit\s+commit\b/.test(cmd)) {
      try {
        const staged = execSync("git diff --cached --name-only", { cwd: process.env.CLAUDE_PROJECT_DIR || process.cwd(), encoding: "utf8" })
          .split(/\r?\n/).filter(Boolean);
        const bad = staged.filter(isForbiddenDataFile);
        if (bad.length) block(`commit cu fișiere ce par date reale: ${bad.join(", ")}`);
      } catch { /* nu e repo git — ignorăm */ }
    }
    break;
  }
  case "scope": {
    if (!isWriteTool) break;
    if (!args.length) break;
    if (!matchesAny(filePath, args)) {
      block(`agentul ${input.agent_type || ""} poate scrie doar în: ${args.join(", ")}. ` +
        `Fișierul ${filePath} aparține altui agent — raportează în secțiunea „Handoff” a raportului, ` +
        `iar orchestratorul îl va delega.`);
    }
    break;
  }
  default:
    process.stderr.write(`[guard] mod necunoscut: ${mode}\n`);
}
process.exit(0);
