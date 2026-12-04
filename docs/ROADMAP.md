# Roadmap

Statusuri: `todo` · `in-progress` · `done` · `blocked(<motiv>)`. Orchestratorul actualizează acest fișier la finalul fiecărui task.

## M0 — Fundație · `done`
- [x] CLAUDE.md, docs, ADR-0001
- [x] Agenți, skill-uri, hooks (guard-uri)
- [x] XcodeGen `project.yml`, app „hello” cu contor persistent în App Group, widget gol
- [x] `BudgetCore` cu `Money` + `AmountParser` + teste
- [x] `ci.yml`, `release.yml`, sursa AltStore (`source.json` pe gh-pages)
- [x] **(utilizator)** repo public, GitHub Pages pe `gh-pages`
- [x] Primul CI verde pe macOS; release v0.1.0 publicat
- [x] **(utilizator)** AltServer pe PC + AltStore pe iPhone + sursă adăugată (SideStore abandonat, ADR-0002)
- [x] **Test critic:** contor 10 → v0.1.1 → update din AltStore → contorul a rămas 10 (2026-11-29)

## M1 — Date · `done`
- [x] BudgetCore: MerchantNormalizer, RulesEngine, Deduplicator, BudgetMath (+ teste)
- [x] `SchemaV1` complet (model din ARCHITECTURE.md), seed categorii românești ierarhice
- [x] StoreSnapshot + MigrationPlan + infrastructura de teste de migrare
- [x] Backup criptat (export/import) + export CSV

## M2 — Design system + introducere manuală · `done`
- [x] Tokens Liquid Glass + neon, GlassCard, MeshGradient animat, haptics (#9)
- [x] AddExpense (tastatură custom, sugestii), listă tranzacții (search, filtre), editare (#10, #11)
- [x] Ecrane categorii și comercianți (CRUD, ierarhie) (#12)

## M3 — Auto-detect Apple Pay · `done`
- [x] `LogTransactionIntent` + AppShortcutsProvider (#14)
- [x] Onboarding Shortcuts în app + `docs/SHORTCUTS_SETUP.md` (#15)
- [x] Inbox `pending` (#16), notificări locale cu acțiuni (#17), AICategorizer (Foundation Models + fallback) (#18)

## M4 — Dashboard și charturi · `done`
- [x] Logică + persistență: rezumat lunar al bugetului total (`MonthlyBudgetCalculator`, `BudgetStore`) (#20)
- [x] Dashboard: inel de buget, „safe to spend azi”, proiecția de final de lună, editor buget lunar (#21)
- [x] Drill-down categorie → subcategorie → comerciant (#22, #23); nivelul „produs” se mută în M5 (depinde de bonuri)
- [x] Trend, comparație MoM, heatmap, ore/zile (#24, #25)

## M5 — Bonuri · `done`
- [x] Logică: `ReceiptLineParser` (fallback heuristic, bonuri românești) + validare total (#27)
- [x] Logică: `ProductNormalizer` + potrivire bon ↔ tranzacție (`ReceiptMatcher`) (#28)
- [x] Persistență: `ReceiptStore` (Receipt + ReceiptItem + Product/PricePoint, legare de tranzacție) (#29)
- [x] Scanare: VisionKit + Vision OCR + `ParsedReceipt` (Foundation Models) cu fallback (permisiune cameră) (#30)
- [x] UI: review bon editabil, salvare (#31)
- [x] Istoric de prețuri, comparație între magazine, drill-down comerciant → produs (#32, #33)

## M6 — Extra · `done`
- [x] Bugete pe categorii + alerte 80/100% (logică, persistență, UI, notificări locale) (#35, #36)
- [x] RecurrenceDetector + calendar abonamente (#37, #39)
- [x] Backup automat săptămânal (#40, #41)
- [x] Face ID + blur în app switcher pentru ecranele cu sume (#42)
- [x] Widgets: mic, mediu și ecran blocat, pe snapshot-ul din App Group (ADR-0003) (#43, #45). Live Activity a fost amânată în M7
- [x] Insights lunare on-device: constatări deterministe + text Foundation Models cu fallback pe șabloane, card în Trends (#46, #47)

## M7 — Polish · `done`
Ordinea convenită: întâi taskurile fără risc pentru date, produsele (migrare) la final, în release separat.
- [x] Conversia fixture-urilor istorice cu mărci reale la nume inventate (fișierele marcate „fixture istoric”) (#49)
- [x] Animații, accesibilitate, performanță (10k tranzacții) (#50, #51, #52)
- [x] Localizare EN (#53)
- [x] ~~Live Activity~~ — renunțat (decizia utilizatorului: widget-urile de pe ecranul blocat acoperă „Rămas azi”; un Live Activity permanent cu sume ar fi prea expus)
- [x] Release v0.9.0 (M7 polish, fără migrare)
- [x] Redenumire/unire produse (alias persistent pentru potrivire → schemă nouă + migrare, necesită aprobare). Mutat din M6; release separat (v0.10.0), cu backup înainte. (#55, #56, #57)
- [x] Release v0.10.0 (migrare V1→V2)

## M8 — Probleme din folosire + abonamente · `done`
Prioritățile utilizatorului (2026-12-01): întâi bug-urile găsite pe telefon (patch v0.10.1), apoi abonamentele trase automat de pe card.
- [x] Fix: tap pe notificare închide aplicația (crash la deschidere din notificare) (#59)
- [x] Fix: săgeata „luna anterioară” din Pe categorii / Tendințe nu reacționează (#59)
- [x] Release v0.10.1 (patch, fără migrare) (#60)
- [x] Abonamente înregistrate automat: la data scadentă, regulile confirmate creează o tranzacție `pending` + notificare „Confirmă” (fără dublură cu plata Apple Pay a aceluiași comerciant) (ADR-0005; #61, #62, #63)
- [x] Filtre salvate în Tranzacții + export CSV pe filtru (#64, #65)
- [x] Release v0.11.0 (fără migrare)
- [x] Fix: proiecție final de lună (din ziua 7, abonamentele neextrapolate), navigare „Pe categorii”, blocat pe lacăt după tap pe notificare (#67)
- [x] Release v0.11.1 (patch, fără migrare) (#68)
- [x] Fix: ștergere produs din „Produse și prețuri”; prețuri unitare de 1 leu după scanare (cantitate greșită de la model); documentată limitarea iOS: plățile Apple Pay online nu declanșează automatizarea (#69)
- [x] Release v0.11.2 (patch, fără migrare)
