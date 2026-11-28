---
name: privacy-check
description: Checklist de confidențialitate pentru un diff sau branch — garantează că aplicația rămâne 100% locală. Folosește-l înainte de fiecare PR și la cererea utilizatorului.
---

# Privacy check

## Automat
- `node scripts/privacy-scan.mjs`. Trebuie să treacă, fără excepții.

## Manual, pe `git diff main...HEAD`
| # | Verificare | Ce cauți |
|---|---|---|
| 1 | Rețea | `URLSession`, `URLRequest`, `Network`, `WebKit`, `CloudKit`, `NSUbiquitous`, URL-uri, `Link(destination:)` spre web |
| 2 | Telemetrie | SDK-uri, `MetricKit` trimis extern, crash reporters |
| 3 | Logare | `print`/`Logger` cu sume, comercianți, text OCR. Permis doar cu `privacy: .private` sau deloc |
| 4 | Stocare | fișiere în afara `AppGroup.storageDirectory` / Documents. `UserDefaults.standard` pentru date financiare (interzis: doar setări) |
| 5 | Export | export necriptat. CSV permis doar la acțiunea explicită a utilizatorului, cu avertisment |
| 6 | Pasteboard | copierea automată a datelor în clipboard |
| 7 | Permisiuni | chei `NS*UsageDescription` sau entitlements noi în `project.yml` (necesită aprobarea utilizatorului) |
| 8 | Repo | fixtures cu date reale, imagini de bonuri, `.store`/`.sqlite` |
| 9 | App switcher | de la M6, conținutul sensibil se ascunde când aplicația intră în background, dacă e activ Face ID |

## Verdict
`PRIVACY: OK` sau `PRIVACY: PROBLEME`, cu `fișier:linie — risc — fix`.
