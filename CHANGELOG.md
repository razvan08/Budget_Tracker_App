# Changelog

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
