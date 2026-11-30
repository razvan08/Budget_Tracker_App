# Budget Tracker (iOS) — instrucțiuni pentru Claude

Aplicație iOS 26 de tracking al bugetului, **100% locală** (zero rețea, zero analytics), distribuită prin **AltStore** (AltStore Classic + AltServer pe Windows, ADR-0002; IPA nesemnat construit în GitHub Actions). Proprietarul lucrează de pe Windows și de pe telefon (Claude Code web), deci **nimeni nu are Xcode local**: validarea iOS se face doar în CI.

## Citește întâi
- `docs/ARCHITECTURE.md` — arhitectura, modelul de date, reguli de persistență.
- `docs/ROADMAP.md` — milestone-uri și status (sursa de adevăr pentru „ce urmează”).
- `docs/AGENTS.md` — echipa de agenți, cine ce face, politica de escaladare.
- `docs/adr/` — decizii de arhitectură (nu le contrazice fără ADR nou).

## Reguli absolute (guard-urile din `.claude/hooks/` le impun)
1. **Fără rețea în app**: interzis `URLSession`, `import Network`, `WebKit`, SDK-uri terțe, URL-uri http(s) în `App/`, `Widgets/`, `Packages/`.
2. **Zero dependențe externe** în app/pachete (SPM remote packages interzise fără aprobarea utilizatorului).
3. **Nu schimba niciodată** `PRODUCT_BUNDLE_IDENTIFIER`, App Group ID-ul sau o schemă SwiftData deja lansată (vezi `.claude/frozen.txt`). Schimbare de schemă = `SchemaVN` nou + migrare + test de migrare.
4. **Fără date personale reale** în repo: fixtures doar sintetice, cu nume inventate pentru comercianți și mărci (guard-ul `privacy` blochează lanțurile reale în teste; excepție doar cu marcaj `// fixtures: mărci reale permise — <motiv>`); fără imagini de bonuri reale, fără `.sqlite`/`.store`.
5. Nu edita `.pbxproj` — proiectul se generează din `project.yml` (XcodeGen).
6. Logica pură merge în `Packages/BudgetCore` (fără UIKit/SwiftUI/SwiftData), ca să fie testabilă pe Linux.
7. Bani: întotdeauna `Decimal` / `Money`, niciodată `Double`.
8. Text vizibil utilizatorului: în română, prin `String(localized:)` / `Localizable.xcstrings`.

## Flux de lucru
- Sesiunea principală rulează ca agentul `orchestrator` (vezi `.claude/settings.json`).
- Un task = un branch `feat/<milestone>-<slug>` → PR → CI verde → `code-reviewer` + `privacy-guardian` → merge.
- Release: skill-ul `release` (tag `vX.Y.Z` → `release.yml` → IPA + sursă AltStore).

## Comenzi
- Teste logică (Linux/macOS, dacă există Swift): `swift test --package-path Packages/BudgetCore`
- Generare proiect (macOS): `xcodegen generate`
- Status CI: `gh run list --limit 5`, `gh run view <id> --log-failed`
