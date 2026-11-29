# Checklist QA manual (pe telefon)

Rulează secțiunea milestone-ului după fiecare release care îl atinge. Bifează în PR-ul de release.

## M0
- [x] Aplicația se instalează din sursa AltStore și pornește.
- [x] Contorul de pe ecranul principal crește la tap și rămâne după închiderea aplicației.
- [x] După un release nou și *Update* din AltStore, contorul are aceeași valoare.
- [ ] Widget-ul arată valoarea contorului (App Group funcțional).
- [ ] Settings → Privacy & Security → App Privacy Report: zero activitate de rețea pentru „Buget”.

## M1+
(se completează de `docs-writer` la începutul fiecărui milestone)

## M3 — Apple Pay / Shortcuts
Ghid: `docs/SHORTCUTS_SETUP.md`.
- [ ] Configurare: automatizarea Tranzacție (Apple Pay) cu „Rulează imediat”, acțiunea „Înregistrează plată” cu Sumă, Comerciant și Card legate.
- [ ] Plată mică cu Apple Pay → dialog „Sumă · Comerciant → Categorie” → tranzacția apare în Tranzacții.
- [ ] Aceeași plată repetată în 10 minute → „Plată deja înregistrată”, fără tranzacție nouă.
- [ ] Sumă nerecunoscută sau fără categorie → „De verificat: …”, iar tranzacția apare în listă (inbox-ul „de verificat” vine în task-ul următor).
- [ ] Plată cu un card care nu e în lista automatizării → nicio înregistrare.
- [ ] Apple Pay anulat (sheet închis fără plată) → nicio înregistrare și niciun dialog.
- [ ] Tranzacții: cardul „Înregistrează automat plățile Apple Pay” apare cât timp nu există nicio plată Apple Pay; „Configurează” deschide ghidul; X îl ascunde definitiv.
- [ ] Ghidul: butonul Scurtături deschide aplicația Scurtături.
- [ ] Gestionare → „Automatizare Apple Pay” arată „Ultima plată detectată” după testul de mai sus.
