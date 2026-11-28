---
name: add-feature
description: Fluxul complet de livrare a unui feature sau task din ROADMAP — de la plan la PR merge-uit. Folosește-l (orchestratorul) ori de câte ori începi un item din docs/ROADMAP.md.
---

# Livrarea unui feature

## 0. Pregătire
- `git switch main && git pull` → `git switch -c feat/m<N>-<slug>`
- Recitește itemul din `docs/ROADMAP.md` și secțiunea relevantă din `docs/ARCHITECTURE.md`.

## 1. Arhitectură (doar dacă e nevoie)
Deleagă `ios-architect` dacă task-ul:
- adaugă sau schimbă modele SwiftData;
- introduce un modul sau serviciu nou;
- folosește un framework Apple nefolosit până acum;
- contrazice un ADR.

## 2. Implementare, în ordinea dependențelor
| Pas | Agent | Livrabil |
|---|---|---|
| a | `core-logic-engineer` | tipuri și algoritmi în BudgetCore + teste |
| b | `data-engineer` | modele, interogări, migrare + teste |
| c | `intelligence-engineer` / `integrations-engineer` | servicii |
| d | `swiftui-engineer` | ecrane, componente, preview-uri |
| e | `devops-engineer` | `project.yml` (permisiuni, targets), CI |

Pașii independenți (ex. a + e) rulează în paralel. Fiecare brief conține:
- **Obiectiv** (1 frază) și **criterii de acceptare** (bullet-uri testabile);
- **Fișiere/zone** permise și ce NU se atinge;
- **Contract cu ceilalți pași** (semnături de funcții, nume de tipuri).

## 3. Verificare
1. Toate rapoartele: **Teste** completat, **Riscuri** evaluate, **Handoff** gol sau rezolvat.
2. `test-runner` (haiku) rulează tot ce se poate local.
3. **În paralel:** `code-reviewer` + `privacy-guardian`. Problemele `blocker`/`major` se trimit agentului responsabil, maxim 2 runde.

## 4. PR
```
git add -A && git commit -m "feat(m<N>): <ce>"
git push -u origin HEAD
gh pr create --title "<ce>" --body-file <fișier temporar>
```
Corpul PR-ului conține:
- **Ce**
- **De ce**
- **Teste**
- **Impact asupra datelor** (da/nu)
- **QA manual** (din `docs/QA.md`)
- **Decizii automate**

## 5. CI → merge
- `gh pr checks --watch`. Dacă pică → `ci-triage` → agentul responsabil → push. Maxim 3 iterații, apoi escaladare.
- Verde + review aprobat → `gh pr merge --squash --delete-branch`.
- Actualizează `docs/ROADMAP.md` (`[x]`) și deleagă `docs-writer` pentru CHANGELOG.

## 6. Release (dacă milestone-ul e complet sau utilizatorul a cerut)
Skill-ul `release`.
