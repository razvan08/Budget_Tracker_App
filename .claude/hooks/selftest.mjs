#!/usr/bin/env node
// Teste pentru guard-uri: `node .claude/hooks/selftest.mjs` (rulează și în CI).
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { dirname, join, resolve } from "node:path";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const guard = join(here, "guard.mjs");
const verify = join(here, "verify.mjs");

function run(script, args, payload) {
  const r = spawnSync(process.execPath, [script, ...args], {
    input: JSON.stringify(payload), encoding: "utf8", env: { ...process.env, CLAUDE_PROJECT_DIR: root },
  });
  return { code: r.status, out: r.stdout, err: r.stderr };
}
const write = (file_path, content) => ({ tool_name: "Write", tool_input: { file_path: join(root, file_path), content } });
const edit = (file_path, old_string, new_string) => ({ tool_name: "Edit", tool_input: { file_path: join(root, file_path), old_string, new_string } });
const bash = (command) => ({ tool_name: "Bash", tool_input: { command } });

const cases = [
  // privacy
  ["privacy blochează URLSession", ["privacy"], write("App/Features/X.swift", "let s = URLSession.shared"), 2],
  ["privacy blochează import Network", ["privacy"], write("App/Services/Y.swift", "import Network\n"), 2],
  ["privacy blochează URL în pachet", ["privacy"], write("Packages/BudgetCore/Sources/BudgetCore/Z.swift", "let u = \"https://x.io\""), 2],
  ["privacy blochează dependență remote", ["privacy"], write("Packages/BudgetCore/Package.swift", ".package(url: \"x\", from: \"1.0.0\")"), 2],
  ["privacy permite cod local", ["privacy"], write("App/Features/X.swift", "import SwiftUI\nstruct A {}"), 0],
  ["privacy ignoră docs", ["privacy"], write("docs/RELEASE.md", "https://github.com"), 0],
  ["privacy blochează mărci reale în fixtures", ["privacy"], write("App/Tests/Persistence/NewTests.swift", "let m = \"Netflix\""), 2],
  ["privacy blochează lanț real în teste BudgetCore", ["privacy"], write("Packages/BudgetCore/Tests/BudgetCoreTests/X.swift", "let m = \"KAUFLAND 0001\""), 2],
  ["privacy permite fixtures inventate", ["privacy"], write("App/Tests/Persistence/NewTests.swift", "let m = \"Magazin Test A\""), 0],
  ["privacy permite mărci reale cu marcaj explicit", ["privacy"], write("App/Tests/Persistence/NewTests.swift", "// fixtures: mărci reale permise — euristică\nlet m = \"Lidl\""), 0],
  ["privacy permite mărci în sursa euristicii", ["privacy"], write("Packages/BudgetCore/Sources/BudgetCore/H.swift", "let k = \"lidl\""), 0],
  // datafiles
  ["datafiles blochează .sqlite", ["datafiles"], write("App/Tests/real.sqlite", "x"), 2],
  ["datafiles blochează poză bon", ["datafiles"], write("App/Tests/bon.jpg", "x"), 2],
  ["datafiles permite fixtures sintetice", ["datafiles"], write("App/Tests/Fixtures/Synthetic/bon.jpg", "x"), 0],
  // frozen
  ["frozen blochează schimbarea bundle ID", ["frozen"],
    edit("project.yml", "PRODUCT_BUNDLE_IDENTIFIER: com.razvan08.budgettracker\n", "PRODUCT_BUNDLE_IDENTIFIER: com.other.app\n"), 2],
  ["frozen blochează schimbarea App Group", ["frozen"],
    edit("App/Shared/AppGroup.swift", 'static let declaredIdentifier = "group.com.razvan08.budgettracker"', 'static let declaredIdentifier = "group.x"'), 2],
  ["frozen permite alte edituri în project.yml", ["frozen"], edit("project.yml", 'MARKETING_VERSION: "0.1.0"', 'MARKETING_VERSION: "0.2.0"'), 0],
  // bash
  ["bash blochează push --force", ["bash"], bash("git push --force origin main"), 2],
  ["bash blochează ștergere tag", ["bash"], bash("git tag -d v1.0.0"), 2],
  ["bash blochează reset --hard", ["bash"], bash("git reset --hard HEAD~3"), 2],
  ["bash blochează rm -rf /", ["bash"], bash("rm -rf / --no-preserve-root"), 2],
  ["bash blochează --no-verify", ["bash"], bash("git commit --no-verify -m x"), 2],
  ["bash permite git status", ["bash"], bash("git status"), 0],
  ["bash permite rm -rf build", ["bash"], bash("rm -rf build/DerivedData"), 0],
  // scope
  ["scope blochează în afara zonei", ["scope", "Packages/BudgetCore/**"], write("App/Features/X.swift", "x"), 2],
  ["scope permite în zonă", ["scope", "Packages/BudgetCore/**"], write("Packages/BudgetCore/Sources/BudgetCore/A.swift", "x"), 0],
  ["scope cu alternative", ["scope", "App/Services/{Notifications,AppLock}/**"], write("App/Services/AppLock/L.swift", "x"), 0],
  ["scope ignoră Read", ["scope", "docs/**"], { tool_name: "Read", tool_input: { file_path: join(root, "App/x.swift") } }, 0],
];

let failed = 0;
for (const [name, args, payload, expected] of cases) {
  const r = run(guard, args, payload);
  const ok = r.code === expected;
  if (!ok) failed++;
  console.log(`${ok ? "✔" : "✘"} ${name}${ok ? "" : ` (exit ${r.code}, așteptat ${expected}) ${r.err}`}`);
}

// verify: contractul de raport
const v1 = run(verify, [], { last_assistant_message: "Gata, am terminat." });
const v1ok = v1.out.includes('"decision":"block"');
const v2 = run(verify, [], { last_assistant_message: "## Raport\nFișiere: a\nTeste: ok\nRiscuri: -\nHandoff: -" });
const v2ok = v2.out.trim() === "";
const v3 = run(verify, [], { stop_hook_active: true, last_assistant_message: "x" });
const v3ok = v3.out.trim() === "";
for (const [name, ok] of [["verify cere raportul", v1ok], ["verify acceptă raport complet", v2ok], ["verify evită bucla", v3ok]]) {
  if (!ok) failed++;
  console.log(`${ok ? "✔" : "✘"} ${name}`);
}

console.log(failed ? `\n${failed} teste au picat` : "\nToate guard-urile funcționează.");
process.exit(failed ? 1 : 0);
