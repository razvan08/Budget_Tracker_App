---
name: ci-debug
description: Diagnosticarea eficientă a eșecurilor din GitHub Actions (ci.yml, release.yml) pentru proiectul iOS — fără a citi loguri uriașe. Folosește-l când un check pică.
---

# Debug CI

## Găsește eșecul
```
gh run list --limit 5
gh run view <id>                       # job-uri și pași
gh run view <id> --log-failed | tail -n 300
```
Nu citi logul complet: xcodebuild produce zeci de mii de linii.

## Tipare frecvente
| Simptom | Cauză probabilă | Fix |
|---|---|---|
| `error: cannot find 'X' in scope` | API iOS 26 greșit, import lipsă sau fișier în target greșit | verifică numele API-ului, `import`, `sources` în `project.yml` |
| `Sending 'x' risks causing data races` | Swift 6 strict concurrency | `@MainActor`, `Sendable`, `nonisolated`, actori |
| `Unable to find a destination` | simulator inexistent pe runner | `scripts/pick-simulator.sh`; verifică imaginea runner-ului |
| `xcode-select: error` / Xcode vechi | imaginea `macos-26` nu are Xcode 26 | `setup-xcode` cu `latest-stable`; verifică imaginea runner-ului |
| Linux: `no such module 'X'` în BudgetCore | API Apple-only în pachet | înlocuire cu Foundation pur sau `#if canImport` |
| `Lipsesc entitlements` în package-ipa | entitlements negenerate sau cale greșită | `xcodegen generate` rulat? căile din `project.yml` |
| gh-pages push refuzat | permisiuni Actions read-only | utilizatorul: Settings → Actions → Workflow permissions → Read and write |
| Gitleaks a găsit ceva | secret sau token în commit | **escaladare imediată la utilizator**, nu rescrie istoria singur |

## Reguli
- Maxim 3 încercări de fix pe același eșec, apoi escaladare cu diagnosticul.
- Eșecuri de infrastructură (runner, rețea GitHub): un singur re-run (`gh run rerun <id> --failed`), apoi raport.
