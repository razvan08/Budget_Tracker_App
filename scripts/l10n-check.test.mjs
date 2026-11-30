// Rulare: node --test scripts/l10n-check.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { extractKeys, compare, addMissing } from './l10n-check.mjs';

const keys = (s) => extractKeys(s).map((k) => k.key);

test('interpolări: Int → %lld, Double → %lf, necunoscut → %@ incert', () => {
  const r = extractKeys('String(localized: "A \\(80)% b \\(Double(x)) c \\(name)")');
  assert.equal(r[0].key, 'A %lld%% b %lf c %@');
  assert.equal(r[0].uncertain, true);
  assert.deepEqual(keys('let n: Int = 1\nText("\\(n) buc.")'), ['%lld buc.']);
  assert.deepEqual(keys('String(localized: "\\(items.count) elemente")'), ['%lld elemente']);
});

test('escape-uri și % literal', () => {
  assert.deepEqual(keys('Text("Spune \\"salut\\"\\nGata 100%")'), ['Spune "salut"\nGata 100%%']);
});

test('verbatim, fără litere, concatenări, comentarii și multi-linie ignorate', () => {
  assert.deepEqual(keys('Text(verbatim: "Abc")'), []);
  assert.deepEqual(keys('Text("123 %")\nText("\\(a)")'), []);
  assert.deepEqual(keys('Text("Abc" + x)'), []);
  assert.deepEqual(keys('// Text("Comentat")\n/* Button("Altul") */'), []);
  assert.deepEqual(keys('Text("""\nAbc\n""")'), []);
});

test('apeluri SwiftUI acoperite', () => {
  const src = 'Label("L", systemImage: "x") Button("B", role: .cancel) {} .navigationTitle("T")\n' +
    '.accessibilityLabel("Eticheta") Section("S") ContentUnavailableView("Gol", systemImage: "y")';
  assert.deepEqual(keys(src).sort(), ['B', 'Eticheta', 'Gol', 'L', 'S', 'T']);
});

test('compare: lipsă / fără en / stale', () => {
  const cat = { strings: { A: { localizations: { en: { stringUnit: { state: 'translated', value: 'a' } } } }, B: { extractionState: 'manual' }, Z: {} } };
  const r = compare(new Map([['A', {}], ['B', {}], ['C', {}]]), cat);
  assert.deepEqual([r.missing[0].key, r.noEn[0].key, r.stale[0].key], ['C', 'B', 'Z']);
});

test('addMissing păstrează octeții existenți și stilul Xcode', () => {
  const t = '{\n  "sourceLanguage" : "ro",\n  "strings" : {\n    "A" : {\n      "x" : 1\n    }\n  },\n  "version" : "1.0"\n}\n';
  const o = addMissing(t, ['Nou']);
  assert.ok(o.includes('    "A" : {\n      "x" : 1\n    },\n    "Nou" : {\n      "extractionState" : "manual"\n    }\n  },'));
  assert.equal(JSON.parse(o).strings.Nou.extractionState, 'manual');
});

test('Intents/Widgets certe; title: literal = candidat incert', () => {
  const src = 'static let title: LocalizedStringResource = "Înregistrează"\n@Parameter(title: "Sumă")\n' +
    '.configurationDisplayName("Buget")\n.description("Rezumat scurt")\ncard(title: "Evoluție")';
  const r = extractKeys(src);
  assert.deepEqual(r.filter((k) => !k.candidate).map((k) => k.key).sort(), ['Buget', 'Rezumat scurt', 'Sumă', 'Înregistrează'].sort());
  assert.deepEqual(r.filter((k) => k.candidate).map((k) => k.key), ['Evoluție']);
});
