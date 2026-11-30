# Echipa de agenți

Definițiile sunt în `.claude/agents/*.md`, iar skill-urile în `.claude/skills/*/SKILL.md`. Guard-urile sunt în `.claude/hooks/`, configurate în `.claude/settings.json` (global) și în frontmatter-ul fiecărui agent (scope).

## Cum funcționează
```
Tu (chat / Claude Code web de pe telefon)
  │
  ▼
orchestrator (opus) ── sesiunea principală, "agent": "orchestrator" în settings.json
  │ citește ROADMAP → alege task → branch → deleagă → verifică → PR → CI → merge
  │
  ├── ios-architect (opus) ............ ADR-uri, schemă de date
  ├── core-logic-engineer (sonnet) .... Packages/BudgetCore + teste (Linux)
  ├── data-engineer (sonnet) .......... SwiftData, migrări, backup
  ├── swiftui-engineer (sonnet) ....... UI, design system, charturi, widgets
  ├── intelligence-engineer (sonnet) .. OCR bonuri, Foundation Models, categorisire
  ├── integrations-engineer (sonnet) .. App Intents/Shortcuts, notificări, Face ID
  ├── devops-engineer (sonnet) ........ project.yml, GitHub Actions, release
  ├── docs-writer (haiku) ............. README, CHANGELOG, ghiduri, QA
  │
  └── gates (read-only)
      ├── code-reviewer (sonnet) ...... review diff, verdict APROBAT / CERE MODIFICĂRI
      ├── privacy-guardian (haiku) .... PRIVACY: OK / PROBLEME
      ├── test-runner (haiku) ......... rulează teste, rezumă
      └── ci-triage (haiku) ........... diagnostic pe loguri GitHub Actions
```

**De ce modele diferite:**
- **opus** doar unde contează judecata: planificare, arhitectură.
- **sonnet** pentru scris cod.
- **haiku** pentru citit și rezumat (loguri, teste, scanări), sarcini ieftine și repetitive.

## Garanții (guard-uri)
| Guard | Când | Ce blochează |
|---|---|---|
| `privacy` | orice scriere | rețea, analytics, URL-uri, dependențe remote în codul app; mărci/lanțuri reale în fixtures de test (fără marcaj de excepție) |
| `frozen` | orice scriere | schimbarea bundle ID, App Group, schemelor lansate |
| `datafiles` | orice scriere | DB-uri, backup-uri, poze de bonuri în repo |
| `bash` | orice comandă shell | force-push, ștergere tag/release, `reset --hard`, `--no-verify`, `rm -rf` periculos, commit cu date reale |
| `scope` | scrierile unui agent | fișiere în afara zonei agentului |
| `verify` (SubagentStop) | finalul unui agent | raport incomplet; teste BudgetCore picate |
| `post-format` | după scriere | formatare `swift-format`, dacă există |

În CI, aceleași reguli rulează pe tot repo-ul: `scripts/privacy-scan.mjs`, `.claude/hooks/selftest.mjs`, `scripts/validate-claude-config.py`, plus Gitleaks.

## Contractul de raport
Fiecare agent (în afară de orchestrator) termină cu:
```
## Raport
- **Fișiere**: …
- **Teste**: …
- **Riscuri**: …
- **Handoff**: …
- **Întrebări**: …
```
Hook-ul `verify` nu lasă agentul să termine fără raport.

## Când ești întrebat
Vezi secțiunea „Escaladare” din `.claude/agents/orchestrator.md`. Pe scurt:
- date existente în pericol;
- permisiuni noi;
- dependențe;
- rețea;
- UX major;
- milestone nou;
- release cu migrare;
- CI blocat după 3 încercări.

## Reutilizare în alte proiecte
Agenții `code-reviewer`, `privacy-guardian`, `test-runner`, `ci-triage` și `docs-writer`, precum și guard-urile `bash`/`scope`/`verify`, sunt generici. Copiază `.claude/` și ajustează:
- `.claude/frozen.txt`;
- `PRIVACY_SCOPE` și regulile din `.claude/hooks/rules.mjs`;
- căile de scope din frontmatter-ul agenților.

## Extindere
1. Agent nou: `.claude/agents/<nume>.md`, cu `name`, `description` (când să fie folosit), `model`, `tools`/`disallowedTools`, hook de `scope`, hook `Stop` → `verify.mjs`, și contractul de raport.
2. Adaugă-l în tabelul de mai sus și în lista de delegare din `orchestrator.md`.
3. Rulează `python scripts/validate-claude-config.py`.
