# ADR-0002: AltStore Classic în loc de SideStore pentru instalare

- **Status:** acceptat (înlocuiește partea de distribuție din ADR-0001)
- **Data:** 2026-11-29

## Context
SideStore a cerut un fișier de pairing pe care nu l-a acceptat ca valid, nici după export din iloader. Instalarea a eșuat cu codul 28, nedocumentat. Utilizatorul are un PC cu Windows care poate rula AltServer.

## Decizie
Instalarea și update-urile se fac prin **AltStore Classic + AltServer pentru Windows**, cu Apple ID gratuit. Pipeline-ul rămâne neschimbat: IPA nesemnat + `ldid`, iar `source.json` e în format AltStore pe `gh-pages`. Cheia `ALTAppGroups` din Info.plist e înțeleasă de AltStore.

## Alternative respinse
- **SideStore:** blocat la pairing file. Ar evita PC-ul la refresh, dar nu a funcționat.
- **Sideloadly:** fără update-uri din telefon (descărcare manuală a IPA-ului la fiecare versiune).
- **Cont Apple Developer + TestFlight:** 99 $/an, respins inițial.

## Consecințe
- (+) Fără pairing file. Update-urile apar în AltStore din sursa noastră, fără modificări de cod.
- (−) Reîmprospătarea la 7 zile cere PC-ul pornit, cu AltServer, pe același Wi-Fi (sau cablu).
- (!) **Un singur tool de instalare.** Trecerea la alt tool poate schimba bundle ID-ul sau App Group-ul, deci container nou, adică date „pierdute” până la restaurarea dintr-un backup.
