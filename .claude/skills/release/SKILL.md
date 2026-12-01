---
name: release
description: Publică o versiune nouă a aplicației pe telefonul utilizatorului prin AltStore (tag → release.yml → IPA + source.json). Folosește-l la finalul unui milestone sau când utilizatorul cere un build nou.
---

# Release

## Pre-verificări (toate obligatorii)
1. `main` e verde în CI: `gh run list --branch main --limit 3`.
2. `docs/ROADMAP.md` și `CHANGELOG.md` sunt actualizate.
3. **Migrare de date în acest release?** Verifică `git diff <ultimul-tag>..main -- App/Persistence/Schema`.
   - **Da** → OPREȘTE-TE și cere confirmarea utilizatorului: „Release-ul conține migrarea VX→VY. Fă un backup din Gestionare → Backup și restaurare (parolă + folder setate, apoi „Fă backup acum”) înainte de update. Continui?”
   - Dacă e prima schemă lansată, propune adăugarea ei în `.claude/frozen.txt` după release.
4. Versiune (semver):
   - **minor** pentru un milestone sau un feature nou;
   - **patch** pentru fix-uri;
   - **major** doar cu acordul utilizatorului.

## Publicare
```
git switch main && git pull
git tag -a vX.Y.Z -m "Buget vX.Y.Z — <rezumat>"
git push origin vX.Y.Z
```
Alternativă: `gh workflow run release.yml -f version=X.Y.Z -f notes="..."`. Sau un PR cu label-ul `release`, la merge.

## După
- `gh run watch` pe rularea Release. Dacă pică → skill `ci-debug`.
- Verifică:
  - `gh release view vX.Y.Z` conține `Budget.ipa`;
  - `source.json` de pe gh-pages are versiunea nouă.
- Spune utilizatorului:
  > „v X.Y.Z e gata: deschide AltStore → My Apps → Update. Verifică <1–3 puncte din docs/QA.md>.”

## Interzis
- Ștergerea sau re-crearea unui tag ori release existent (guard `bash`).
- Release din alt branch decât `main`.
