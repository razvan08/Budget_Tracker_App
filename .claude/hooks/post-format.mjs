#!/usr/bin/env node
// PostToolUse: formatează fișierul .swift editat cu swift-format, dacă e instalat. Nu blochează niciodată.
import { readFileSync } from "node:fs";
import { spawnSync } from "node:child_process";

try {
  const input = JSON.parse(readFileSync(0, "utf8") || "{}");
  const file = input.tool_input?.file_path;
  if (file && file.endsWith(".swift")) {
    const probe = spawnSync("swift-format", ["--version"], { encoding: "utf8" });
    if (probe.status === 0) spawnSync("swift-format", ["format", "--in-place", file], { encoding: "utf8", timeout: 30_000 });
  }
} catch { /* niciodată blocant */ }
process.exit(0);
