# Changelog

## v0.4.0 — M3: Auto-detect Apple Pay
Plățile făcute cu Apple Pay se pot înregistra singure, fără să deschizi aplicația.

- **Plăți Apple Pay înregistrate automat**: acțiunea „Înregistrează plată” pentru automatizarea „Tranzacție” din Scurtături. Rulează fără să deschizi aplicația, recunoaște suma, comerciantul și categoria. Plățile duble în 10 minute sunt ignorate.
- **Ghid în aplicație**: Gestionare → „Automatizare Apple Pay” (pași, buton spre Scurtături, „Ultima plată detectată”). Ghidul complet este în `docs/SHORTCUTS_SETUP.md`. Card în Tranzacții până la prima plată.
- **Inbox „De verificat”**: plățile fără categorie sau cu sumă necitită. Alegi categoria (cu „Ține minte pentru <comerciant>”), apeși „Confirmă tot” sau ștergi, cu confirmare. Rândurile de verificat au un punct portocaliu.
- **Notificări locale** (opțional, le activezi din ghid): confirmare după fiecare plată, cu „Confirmă” (cere deblocarea) și „Schimbă categoria”. Pe ecranul blocat, cu previzualizările ascunse, apare doar „Plată nouă”.
- **Categorii propuse automat**: pentru comercianții noi, Apple Intelligence (pe telefon, fără internet) sau, dacă lipsește, recunoașterea lanțurilor cunoscute (Lidl, Kaufland, OMV, Glovo…). Propunerile apar ca „Sugestie” în inbox; tu confirmi.

Fără migrare de date față de v0.3.0. Prima versiune care poate cere permisiunea de notificări (doar când apeși butonul din ghid).

## v0.3.0 — M2: Design system + introducere manuală
Prima versiune în care poți folosi aplicația pentru cheltuieli.

- **Tab „Tranzacții”**: lista cheltuielilor pe zile („Azi”, „Ieri”), cu totalul fiecărei zile. Poți căuta după comerciant, categorie sau sumă și poți filtra după perioadă (luna aceasta, luna trecută, ultimele 30 de zile) și după categorii. Tap pe o tranzacție o deschide pentru editare; swipe → „Șterge”, cu confirmare.
- **Adaugă cheltuială** (`+`): tastatură numerică proprie, sugestii de comercianți (cei folosiți des sau recent apar primii), categoria propusă automat, dată, oră și notă.
- **Tab „Gestionare”**:
  - **Categorii**: creezi, editezi (nume, iconiță, culoare, părinte) și reordonezi categoriile. Când ștergi una, alegi unde se mută tranzacțiile ei, iar subcategoriile devin categorii principale.
  - **Comercianți**: redenumești, adaugi aliasuri, alegi categoria implicită, unești doi comercianți sau ștergi unul.
- **Design „Neon Glass”**: fundal animat (static dacă ai activat Reduce Motion), carduri Liquid Glass, haptics.
- Tab-ul **„Diagnostic”** păstrează contorul de test, ca să verifici că datele rămân după update.

Fără migrare de date față de v0.2.0.

## v0.2.0 — M1: Date
Nimic nou pe ecran: versiunea pregătește baza de date a aplicației.

- **Baza de date** (SwiftData `SchemaV1`): tranzacții, categorii, comercianți, bonuri, produse, bugete, abonamente, etichete, reguli de categorisire.
- **Categorii implicite în română**, ierarhice (ex. Alimente → Supermarket), create la prima pornire.
- **Protecție la update**: înainte de orice migrare, aplicația face un snapshot al datelor (ultimele 3 copii).
- **Logica de bază**: recunoașterea comercianților, reguli de categorisire, detectarea dublurilor, calcule de buget.
- **Backup criptat** (AES-256 + parolă) și **export CSV**: logica e gata, ecranul vine într-o versiune viitoare.

⚠️ De la această versiune datele aplicației trăiesc în `Budget.store`. Contorul de test din v0.1.x rămâne.

## v0.1.1
- Test de update prin AltStore (contorul se păstrează).

## v0.1.0
- Schelet aplicație, widget gol, CI + release prin AltStore.
