#!/usr/bin/env node
// CI: aceleași reguli ca guard-urile, aplicate pe tot repo-ul (prinde și ce n-a trecut prin Claude).
import { execSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { privacyViolations, fixtureBrandViolations, isForbiddenDataFile, loadFrozen } from "../.claude/hooks/rules.mjs";

const files = execSync("git ls-files --cached --others --exclude-standard", { encoding: "utf8" }).split(/\r?\n/).filter(Boolean);
const problems = [];

for (const f of files) {
  if (isForbiddenDataFile(f)) problems.push(`${f}: fișier cu aspect de date reale`);
  if (f.endsWith(".swift")) {
    const text = readFileSync(f, "utf8");
    for (const why of privacyViolations(f, text)) problems.push(`${f}: ${why}`);
    for (const why of fixtureBrandViolations(f, text, text)) problems.push(`${f}: ${why}`);
  }
}

for (const { path, text } of loadFrozen().literals) {
  let content = "";
  try { content = readFileSync(path, "utf8"); } catch { problems.push(`${path}: lipsește (fișier cu valori înghețate)`); continue; }
  if (!content.includes(text)) problems.push(`${path}: valoarea înghețată „${text}” a fost modificată`);
}

if (problems.length) {
  console.error("Privacy scan a găsit probleme:\n - " + problems.join("\n - "));
  process.exit(1);
}
console.log(`Privacy scan OK (${files.length} fișiere).`);
