---
name: write-adr
description: Cum se scrie un Architecture Decision Record (ADR) pentru proiect. Folosește-l când se ia o decizie structurală (date, module, framework-uri, distribuție) sau când se schimbă una existentă.
---

# ADR

1. Numărul următor: `ls docs/adr | sort | tail -2` → `NNNN` + 1, pe 4 cifre.
2. Copiază `docs/adr/TEMPLATE.md` în `docs/adr/NNNN-<slug-kebab>.md`.
3. Completează, scurt, maxim ~1 pagină:
   - **Context**: constrângerile concrete. Ale proiectului: local-only, SideStore fără cont plătit, iOS 26, fără Mac local.
   - **Decizie**: o frază clară, apoi detalii.
   - **Alternative respinse**: 1–3, fiecare cu motivul.
   - **Consecințe**: (+) / (−) / (!) risc, mai ales **impactul asupra datelor de pe telefon**.
4. Dacă înlocuiește un ADR vechi, actualizează statusul celui vechi: „înlocuit de ADR-NNNN”.
5. Actualizează `docs/ARCHITECTURE.md` dacă decizia schimbă module, modelul de date sau fluxuri.
6. O decizie care cere aprobarea utilizatorului (vezi politica de escaladare din `orchestrator`) rămâne `propus` până la răspunsul lui.
