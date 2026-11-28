# Buget — tracking local al bugetului (iOS 26)

Aplicație iOS pentru bugetul lunar:
- detectează automat plățile Apple Pay (automatizare Shortcuts, fără acces la card sau la cont);
- permite introducerea manuală a plăților;
- scanează bonurile la nivel de produs, cu OCR și LLM on-device;
- oferă statistici interactive, bugete, abonamente și widget-uri.

**Toate datele rămân pe telefon.** Aplicația nu are cod de rețea, iar regula e impusă automat.

| | |
|---|---|
| Arhitectură | [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) |
| Roadmap | [docs/ROADMAP.md](docs/ROADMAP.md) |
| Agenți Claude | [docs/AGENTS.md](docs/AGENTS.md) |
| Instalare pe iPhone (SideStore) | [docs/RELEASE.md](docs/RELEASE.md) |
| Lucru de pe telefon | [docs/CLOUD_SETUP.md](docs/CLOUD_SETUP.md) |
| QA manual | [docs/QA.md](docs/QA.md) |

## Structură
```
App/                 aplicația iOS (SwiftUI, SwiftData)
Widgets/             widget-uri + Live Activities
Packages/BudgetCore  logică pură, testabilă pe Linux
project.yml          proiect Xcode (XcodeGen)
.claude/             agenți, skill-uri, guard-uri
.github/workflows/   CI (teste) + Release (IPA → SideStore)
```

## Comenzi
```bash
swift test --package-path Packages/BudgetCore   # logică (Linux/macOS)
node .claude/hooks/selftest.mjs                 # guard-uri
node scripts/privacy-scan.mjs                   # scanare confidențialitate
python scripts/validate-claude-config.py        # agenți și skill-uri
```
