#!/usr/bin/env node
// SessionStart: (1) în cloud, adaugă Swift în PATH dacă setup script-ul l-a instalat în /opt/swift;
// (2) injectează în context milestone-ul curent din docs/ROADMAP.md.
import { readFileSync, existsSync, appendFileSync } from "node:fs";
import { join } from "node:path";

const dir = process.env.CLAUDE_PROJECT_DIR || process.cwd();

if (existsSync("/opt/swift/usr/bin/swift") && process.env.CLAUDE_ENV_FILE) {
  appendFileSync(process.env.CLAUDE_ENV_FILE, 'export PATH="/opt/swift/usr/bin:$PATH"\n');
}

try {
  const roadmap = readFileSync(join(dir, "docs/ROADMAP.md"), "utf8");
  const sections = roadmap.split(/\n(?=## )/);
  const current = sections.find((s) => /`in-progress`/.test(s.split("\n")[0])) ||
                  sections.find((s) => /`todo`/.test(s.split("\n")[0]));
  if (current) {
    const open = current.split("\n").filter((l) => /^- \[ \]|^- (?!\[x\])/.test(l)).slice(0, 12);
    process.stdout.write(`Milestone curent: ${current.split("\n")[0].replace(/^## /, "")}\nRămas:\n${open.join("\n")}\n`);
  }
} catch { /* fără roadmap — nimic de injectat */ }
process.exit(0);
