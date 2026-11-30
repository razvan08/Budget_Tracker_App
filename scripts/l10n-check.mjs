#!/usr/bin/env node
// l10n-check: extrage cheile de localizare din surse Swift (ca Xcode) și le
// compară cu catalogurile .xcstrings. Xcode nu rulează local, iar CI nu scrie
// înapoi în catalog, deci acest script e „sursa de adevăr” pentru chei lipsă.
// Fără dependențe (doar Node). Moduri: --report (implicit) | --check | --add-missing | --json
import { readFileSync, writeFileSync, readdirSync, existsSync, statSync } from 'node:fs';
import { join, relative, sep } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

// Apeluri al căror prim argument literal este cheie de localizare.
const OPENERS = [
  /\bString\(\s*localized:\s*"/g, /\bText\(\s*"/g, /\bLabel\(\s*"/g, /\bButton\(\s*"/g,
  /\.navigationTitle\(\s*"/g, /\bToggle\(\s*"/g, /\bSection\(\s*"/g, /\.alert\(\s*"/g,
  /\.confirmationDialog\(\s*"/g, /\bLocalizedStringKey\(\s*"/g, /\bLocalizedStringResource\(\s*"/g,
  /\.accessibility(?:Label|Hint|Value)\(\s*"/g, /\bContentUnavailableView\(\s*"/g,
  // Widgets / App Intents (chei certe)
  /\.configurationDisplayName\(\s*"/g, /\.description\(\s*"/g, /\bIntentDescription\(\s*"/g,
  /\bDisplayRepresentation\(\s*title:\s*"/g, /@Parameter\(\s*title:\s*"/g,
  /\b(?:TextField|SecureField)\(\s*"/g, /\bSummary\(\s*"/g, /\bText\([^"\n()]*\?\s*"/g, /\bText\([^"\n()]*\?\s*"[^"\n]*"\s*:\s*"/g, // ternar în Text
  /\bLocalizedStringResource\s*=\s*"/g, /\bLocalizedStringKey\s*=\s*"/g,
];
// Candidate: parametri `title:`/`label:`… cu literal; tipul parametrului nu se deduce → marcate „incert”.
// Nu intră în „lipsă” (nu se adaugă automat); se raportează separat și doar curăță „stale”.
const CANDIDATES = [/\b(?:title|label|subtitle|placeholder|prompt)\s*:\s*"/g];
const INT_T = /^(?:U?Int(?:8|16|32|64)?)$/, FP_T = /^(?:Double|Float|CGFloat|Float80)$/;

/** Înlocuiește comentariile cu spații (păstrează offset-urile); ține cont de string-uri. */
export function stripComments(src) {
  let out = '', i = 0;
  while (i < src.length) {
    const c = src[i], n = src[i + 1];
    if (c === '/' && n === '/') { while (i < src.length && src[i] !== '\n') { out += ' '; i++; } }
    else if (c === '/' && n === '*') {
      let d = 0;
      do {
        if (src[i] === '/' && src[i + 1] === '*') { d++; out += '  '; i += 2; }
        else if (src[i] === '*' && src[i + 1] === '/') { d--; out += '  '; i += 2; }
        else { out += src[i] === '\n' ? '\n' : ' '; i++; }
      } while (d > 0 && i < src.length);
    } else if (c === '"') { const e = readString(src, i); out += src.slice(i, e.end); i = e.end; }
    else { out += c; i++; }
  }
  return out;
}

/** Citește un literal Swift începând la `"`. Returnează {parts, end}; parts = text | {expr}. */
export function readString(src, start) {
  let i = start + 1, text = '', parts = [];
  while (i < src.length && src[i] !== '"') {
    if (src[i] === '\\') {
      const n = src[i + 1];
      if (n === '(') { // interpolare: potrivește parantezele, cu string-uri imbricate
        let d = 1, j = i + 2;
        while (j < src.length && d > 0) {
          if (src[j] === '"') j = readString(src, j).end;
          else { if (src[j] === '(') d++; else if (src[j] === ')') d--; j++; }
        }
        if (text) parts.push(text); text = '';
        parts.push({ expr: src.slice(i + 2, j - 1).trim() });
        i = j; continue;
      }
      const map = { n: '\n', t: '\t', r: '\r', '0': '\0', '\\': '\\', '"': '"', "'": "'" };
      if (n === 'u' && src[i + 2] === '{') {
        const e = src.indexOf('}', i); text += String.fromCodePoint(parseInt(src.slice(i + 3, e), 16)); i = e + 1; continue;
      }
      text += map[n] ?? n; i += 2; continue;
    }
    text += src[i++];
  }
  if (text) parts.push(text);
  return { parts, end: i + 1 };
}

/** Tip format pentru o expresie interpolată → {spec, uncertain}. */
export function formatSpec(expr, fileSrc = '') {
  const lastId = (expr.match(/(?:^|\.)([A-Za-z_]\w*)$/) || [])[1];
  if (/^-?\d+$/.test(expr) || /^U?Int(?:8|16|32|64)?\(/.test(expr) || /\.count$/.test(expr)) return { spec: '%lld' };
  if (/^-?\d+\.\d+$/.test(expr) || /^(?:Double|Float|CGFloat)\(/.test(expr)) return { spec: '%lf' };
  if (/^"|^String\(/.test(expr)) return { spec: '%@' };
  if (lastId && /^[A-Za-z_][\w.]*$/.test(expr)) {
    // declarație `let x: T`, `var x: T` sau parametru `x: T`
    const decl = new RegExp(`\\b${lastId}\\s*:\\s*([A-Za-z0-9_]+)\\b`).exec(fileSrc);
    if (decl) {
      if (INT_T.test(decl[1])) return { spec: '%lld' };
      if (FP_T.test(decl[1])) return { spec: '%lf' };
      if (decl[1] === 'String') return { spec: '%@' };
    }
    if (new RegExp(`\\b(?:let|var)\\s+${lastId}\\s*=\\s*-?\\d+\\s*$`, 'm').test(fileSrc)) return { spec: '%lld' };
  }
  return { spec: '%@', uncertain: true };
}

/** Extrage cheile dintr-un fișier Swift. Returnează [{key, uncertain, line}]. */
export function extractKeys(source) {
  const src = stripComments(source), found = [], seen = new Set();
  // funcții locale cu parametru LocalizedStringKey/Resource: apelurile `f("…"` sunt chei certe
  const fnOpeners = [];
  for (const m of src.matchAll(/\bfunc\s+(\w+)\s*\(([^)]*)\)/g)) {
    if (/LocalizedString(?:Key|Resource)/.test(m[2])) fnOpeners.push(new RegExp(`\\b${m[1]}\\(\\s*"`, 'g'));
  }
  const all = [...fnOpeners.map((re) => [re, false]), ...OPENERS.map((re) => [re, false]), ...CANDIDATES.map((re) => [re, true])];
  for (const [re, candidate] of all) {
    re.lastIndex = 0;
    for (let m; (m = re.exec(src)); ) {
      const q = m.index + m[0].length - 1;
      if (src.startsWith('"""', q) || seen.has(q)) continue; // multi-linie ignorat; fără duplicate certe/candidate
      seen.add(q);
      const { parts, end } = readString(src, q);
      if (!/^\s*(?:[,):]|$|;|\n)/.test(src.slice(end, end + 40))) continue; // concatenări / expresii: nu e literal pur
      let key = '', uncertain = false;
      for (const p of parts) {
        if (typeof p === 'string') key += p.replace(/%/g, '%%');
        else if (/^\\\.\$\w+$/.test(p.expr)) key += '${' + p.expr.slice(3) + '}'; // AppIntents Summary: \(\.$param)
        else { const f = formatSpec(p.expr, src); key += f.spec; uncertain ||= !!f.uncertain; }
      }
      if (!/\p{L}/u.test(parts.filter((p) => typeof p === 'string').join(''))) continue; // fără litere
      found.push({ key, uncertain, candidate, line: src.slice(0, m.index).split('\n').length });
    }
  }
  return found;
}

function walk(dir, out = []) {
  if (!existsSync(dir)) return out;
  for (const e of readdirSync(dir)) {
    const p = join(dir, e);
    if (statSync(p).isDirectory()) walk(p, out); else if (p.endsWith('.swift')) out.push(p);
  }
  return out;
}

/** Cheie → {uncertain, where[]} pentru o listă de fișiere. */
export function collect(files, root) {
  const keys = new Map();
  for (const f of files) {
    for (const k of extractKeys(readFileSync(f, 'utf8'))) {
      const e = keys.get(k.key) ?? { uncertain: false, candidate: true, where: [] };
      e.uncertain ||= k.uncertain; e.candidate &&= k.candidate; e.where.push(`${relative(root, f)}:${k.line}`); keys.set(k.key, e);
    }
  }
  return keys;
}

const hasEn = (entry) => {
  const en = entry?.localizations?.en;
  if (!en) return false;
  if (en.variations || en.substitutions) return true;
  return !!en.stringUnit?.value && en.stringUnit.state !== 'new';
};

/** Compară cheile din cod cu catalogul. */
export function compare(keys, catalog) {
  const strings = catalog.strings ?? {};
  const missing = [], noEn = [], stale = [], candidates = [], used = new Set();
  for (const [key, info] of keys) {
    let k = key;
    if (!(k in strings) && info.uncertain) { // tip dedus nesigur: acceptă orice variantă %@/%lld/%lf din catalog
      const esc = key.replace(/[.*+?^${}()|[\]\\]/g, '\\$&').replace(/%@/g, '%(?:@|lld|lf)');
      k = Object.keys(strings).find((c) => new RegExp(`^${esc}$`).test(c)) ?? key;
    }
    if (info.candidate) { // doar curăță stale; neconfirmate → listă separată
      if (k in strings) used.add(k); else candidates.push({ key, ...info });
      continue;
    }
    used.add(k);
    if (!(k in strings)) missing.push({ key, ...info });
    else if (!hasEn(strings[k])) noEn.push({ key: k, ...info });
  }
  for (const key of Object.keys(strings)) if (!used.has(key)) stale.push({ key });
  return { missing, noEn, stale, candidates };
}

/** Inserează intrări noi la finalul obiectului "strings", fără a atinge restul octeților. */
export function addMissing(text, newKeys) {
  const m = /"strings"\s*:\s*\{/.exec(text);
  if (!m || !newKeys.length) return text;
  let i = m.index + m[0].length, d = 1;
  while (i < text.length && d > 0) {
    if (text[i] === '"') { i = readString(text, i).end; continue; }
    if (text[i] === '{') d++; else if (text[i] === '}') d--;
    i++;
  }
  const close = i - 1, spaced = /"\s:\s/.test(text); // stil Xcode: `"k" : v`; altfel `"k": v`
  const fmt = (k) => {
    const body = JSON.stringify({ [k]: { extractionState: 'manual' } }, null, 2).split('\n').slice(1, -1)
      .map((l) => '  ' + l).join('\n');
    return spaced ? body.replace(/^(\s*"(?:[^"\\]|\\.)*"): /gm, '$1 : ') : body;
  };
  const block = [...newKeys].sort((a, b) => a.localeCompare(b, 'ro')).map(fmt).join(',\n');
  const before = text.slice(0, close).replace(/\s*$/, '');
  const empty = before.endsWith('{');
  return before + (empty ? '\n' : ',\n') + block + '\n  ' + text.slice(close);
}

function main() {
  const args = new Set(process.argv.slice(2));
  const root = fileURLToPath(new URL('..', import.meta.url));
  const testsDir = join(root, 'App', 'Tests') + sep;
  const targets = [
    { name: 'App', files: walk(join(root, 'App')).filter((f) => !f.startsWith(testsDir)), catalog: join(root, 'App/Resources/Localizable.xcstrings') },
    { name: 'Widgets', files: walk(join(root, 'Widgets')), catalog: join(root, 'Widgets/Localizable.xcstrings') },
  ];
  // AppShortcuts.xcstrings (phrases) nu se verifică: cheile nu apar ca literale Text/String în surse.
  const results = [];
  for (const t of targets) {
    const text = readFileSync(t.catalog, 'utf8');
    const r = compare(collect(t.files, root), JSON.parse(text));
    if (args.has('--add-missing') && r.missing.length) {
      writeFileSync(t.catalog, addMissing(text, r.missing.map((x) => x.key)));
      console.log(`${t.name}: adăugate ${r.missing.length} chei în ${relative(root, t.catalog)}`);
    }
    results.push({ name: t.name, ...r });
  }
  if (args.has('--json')) {
    console.log(JSON.stringify(results.map(({ name, missing, noEn, candidates }) => ({ name, missing, noEn, candidates })), null, 2));
  } else if (!args.has('--add-missing')) {
    for (const r of results) {
      console.log(`== ${r.name}: lipsă ${r.missing.length}, fără en ${r.noEn.length}, stale ${r.stale.length}, candidate ${r.candidates.length}`);
      const show = (title, list, f) => { if (list.length) { console.log(`  ${title}:`); list.slice(0, 20).forEach((x) => console.log('   - ' + f(x))); if (list.length > 20) console.log(`   … +${list.length - 20}`); } };
      show('lipsă din catalog', r.missing, (x) => `${JSON.stringify(x.key)}${x.uncertain ? ' [incert]' : ''}  (${x.where[0]})`);
      show('fără traducere en', r.noEn, (x) => `${JSON.stringify(x.key)}${x.uncertain ? ' [incert]' : ''}`);
      show('candidate incerte (title:/label:… fără tip; nu intră în lipsă)', r.candidates, (x) => `${JSON.stringify(x.key)}  (${x.where[0]})`);
      show('stale (nefolosite)', r.stale, (x) => JSON.stringify(x.key));
    }
  }
  if (args.has('--check') && results.some((r) => r.missing.length || r.noEn.length)) process.exit(1);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) main();
