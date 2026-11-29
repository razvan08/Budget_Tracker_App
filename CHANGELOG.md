# Changelog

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
