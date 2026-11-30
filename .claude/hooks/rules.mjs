// Reguli partajate între hook-uri (.claude/hooks/guard.mjs) și CI (scripts/privacy-scan.mjs).
import { readFileSync, existsSync } from "node:fs";
import { join, relative, isAbsolute } from "node:path";

export const projectDir = () => process.env.CLAUDE_PROJECT_DIR || process.cwd();

/** Cale relativă la proiect, cu "/" (pe Windows căile vin cu "\"). */
export function relPath(p) {
  if (!p) return "";
  const abs = isAbsolute(p) ? p : join(projectDir(), p);
  return relative(projectDir(), abs).split("\\").join("/");
}

/** Glob minimal: ** = orice (inclusiv /), * = orice fără /, {a,b} = alternative. */
export function globToRegExp(glob) {
  let re = "";
  for (let i = 0; i < glob.length; i++) {
    const c = glob[i];
    if (c === "*" && glob[i + 1] === "*") { re += ".*"; i++; if (glob[i + 1] === "/") i++; }
    else if (c === "*") re += "[^/]*";
    else if (c === "{") { const end = glob.indexOf("}", i); re += "(" + glob.slice(i + 1, end).split(",").map(escape).join("|") + ")"; i = end; }
    else re += escape(c);
  }
  return new RegExp("^" + re + "$");
}
const escape = (s) => s.replace(/[.+?^$()|[\]\\]/g, "\\$&");

export const matchesAny = (path, globs) => globs.some((g) => globToRegExp(g).test(path));

// ---------- Privacy ----------
/** Cod sursă al aplicației: aici nu are voie să existe rețea/analytics. */
export const PRIVACY_SCOPE = ["App/**/*.swift", "Widgets/**/*.swift", "Packages/**/*.swift"];

export const PRIVACY_RULES = [
  [/\bURLSession\b/, "URLSession (cod de rețea)"],
  [/\bURLRequest\b/, "URLRequest (cod de rețea)"],
  [/^\s*import\s+(Network|WebKit|SafariServices|CloudKit)\b/m, "framework cu acces la rețea"],
  [/\bNW(Connection|Listener|PathMonitor)\b/, "Network.framework"],
  [/\bCKContainer\b|cloudKitDatabase\s*:/, "CloudKit / sincronizare iCloud"],
  [/https?:\/\//, "URL http(s) în codul aplicației"],
  [/\b(Firebase|Crashlytics|Sentry|Amplitude|Mixpanel|Segment|AppsFlyer|Adjust|OneSignal|Bugsnag)\b/, "SDK de analytics/tracking"],
  [/\.package\s*\(\s*url\s*:/, "dependență SPM remote (cere aprobarea utilizatorului)"],
];

export function privacyViolations(path, content) {
  if (!matchesAny(path, PRIVACY_SCOPE) && !path.endsWith("Package.swift")) return [];
  return PRIVACY_RULES.filter(([re]) => re.test(content)).map(([, why]) => why);
}

// ---------- Fixtures sintetice (fără mărci reale) ----------
/** Fișierele de test: fixtures trebuie să folosească nume inventate (CLAUDE.md regula 4). */
export const FIXTURE_SCOPE = ["App/Tests/**/*.swift", "Widgets/**/Tests/**/*.swift", "Packages/**/Tests/**/*.swift"];
/** Lanțuri/servicii reale frecvente pe bonuri și abonamente (case-insensitive, cuvânt întreg). */
export const REAL_BRANDS = /\b(lidl|kaufland|carrefour|auchan|mega ?image|penny|selgros|omv|petrom|rompetrol|lukoil|glovo|tazz|emag|altex|dedeman|ikea|netflix|spotify|hbo|disney|starbucks|mcdonald'?s?|kfc|decathlon|zara|vodafone|enel|engie|uber)\b/i;
/**
 * Excepție explicită, în fișier: `// fixtures: mărci reale permise — <motiv>`
 * (ex. teste pentru euristica de comercianți, care trebuie să recunoască lanțuri reale).
 */
export const REAL_BRANDS_OPT_OUT = /\/\/\s*fixtures:\s*m[ăa]rci reale permise/i;

/** `content` = textul nou; `fileContent` = conținutul întreg al fișierului (pentru marcajul de excepție), dacă e cunoscut. */
export function fixtureBrandViolations(path, content, fileContent = "") {
  if (!matchesAny(path, FIXTURE_SCOPE)) return [];
  if (REAL_BRANDS_OPT_OUT.test(content) || REAL_BRANDS_OPT_OUT.test(fileContent)) return [];
  const m = content.match(REAL_BRANDS);
  return m ? [`marcă/lanț real în fixtures („${m[0]}”) — folosește nume inventate (ex. „Magazin Test A”)`] : [];
}

// ---------- Fișiere cu date reale ----------
export const FORBIDDEN_DATA_FILES = [
  "**/*.{store,sqlite,sqlite-shm,sqlite-wal,store-shm,store-wal,budgetbackup}",
  "**/*.{heic,HEIC,jpg,JPG,jpeg}",
];
/** Imagini permise (assets ale aplicației, fixtures sintetice generate). */
export const ALLOWED_DATA_FILES = ["App/Resources/**", "**/Fixtures/Synthetic/**", "docs/images/**"];

export function isForbiddenDataFile(path) {
  return matchesAny(path, FORBIDDEN_DATA_FILES) && !matchesAny(path, ALLOWED_DATA_FILES);
}

// ---------- Frozen ----------
/** .claude/frozen.txt: `file:<cale>` = fișier înghețat; `literal:<cale>:<text>` = textul trebuie să rămână. */
export function loadFrozen() {
  const f = join(projectDir(), ".claude/frozen.txt");
  if (!existsSync(f)) return { files: [], literals: [] };
  const files = [], literals = [];
  for (const raw of readFileSync(f, "utf8").split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith("#")) continue;
    if (line.startsWith("file:")) files.push(line.slice(5).trim());
    else if (line.startsWith("literal:")) {
      const rest = line.slice(8);
      const idx = rest.indexOf(":");
      literals.push({ path: rest.slice(0, idx).trim(), text: rest.slice(idx + 1).trim() });
    }
  }
  return { files, literals };
}
