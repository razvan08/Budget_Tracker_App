# ADR-0001: Local-only, SideStore, BudgetCore separat

- **Status:** acceptat; tool-ul de instalare e înlocuit de ADR-0002 (AltStore Classic)
- **Data:** 2026-11-28

## Context
Utilizatorul vrea date exclusiv pe telefon, nu are cont Apple Developer plătit și nici Mac. Lucrează de pe Windows și de pe telefon.

## Decizie
1. Aplicația nu conține cod de rețea. Persistența se face cu SwiftData în containerul App Group.
2. Distribuția se face prin SideStore: IPA nesemnat construit în GitHub Actions (macOS), entitlements aplicate cu `ldid`, sursă SideStore publicată pe GitHub Pages.
3. Logica pură stă în pachetul `BudgetCore`, testabil pe Linux.
4. Proiectul Xcode se generează cu XcodeGen.
5. Ținta minimă e iOS 26, ca să putem folosi Foundation Models, Liquid Glass și `RecognizeDocumentsRequest`.

## Consecințe
- (+) Confidențialitate maximă, fără costuri, update-uri de pe telefon.
- (−) Semnătura expiră la 7 zile (SideStore o reîmprospătează automat). Cu contul gratuit poți avea maxim 3 aplicații active.
- (−) Validarea UI se face doar în CI sau pe telefon.
- (!) Dacă aplicația e ștearsă, datele se pierd. De aceea backup-ul automat e obligatoriu (M6, dar cu export manual încă din M1).
