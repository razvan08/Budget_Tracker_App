# Release și instalare pe iPhone (AltStore Classic)

Instalăm aplicația cu **AltStore Classic + AltServer pe Windows**: vezi ADR-0002. Sursa (`source.json`) folosește formatul AltStore, deci e compatibilă și cu SideStore, dar **folosim un singur tool**. Schimbarea tool-ului poate schimba bundle ID-ul sau App Group-ul, adică un container nou, gol.

## Cum funcționează
1. Creezi un tag `vX.Y.Z`, rulezi manual workflow-ul **Release** sau dai merge unui PR cu label-ul `release`.
2. `release.yml` (runner macOS):
   - `xcodegen generate`;
   - `xcodebuild archive` fără semnare;
   - `ldid` aplică entitlements-urile;
   - `Payload/` → `Budget.ipa`.
3. IPA-ul se publică în **GitHub Releases** (`Budget.ipa`).
4. `scripts/update_source.py` actualizează `source.json` și îl publică pe branch-ul `gh-pages`.
5. AltStore vede versiunea nouă în sursă, iar tu apeși **Update** pe telefon. Aplicația e înlocuită și **datele rămân**.

## Configurare o singură dată (utilizator)
### 1. GitHub (gata)
- Repo public.
- Actions → Workflow permissions → **Read and write**.
- Pages → Source: `gh-pages` / root.

Sursa: `https://razvan08.github.io/Budget_Tracker_App/source.json`

### 2. AltServer pe PC (Windows)
1. Instalezi **iTunes** și **iCloud** de pe **site-ul Apple**, nu din Microsoft Store: AltServer nu funcționează cu versiunile din Store.
2. Descarci **AltServer pentru Windows** de pe altstore.io și îl instalezi. Apare ca iconiță (romb) în system tray.
3. Opțional: pornire automată odată cu Windows, ca reîmprospătarea să meargă singură.

### 3. AltStore pe iPhone
1. Dacă ai SideStore instalat, **șterge-l**: contul gratuit permite maxim 3 aplicații sideloaded active.
2. Conectezi iPhone-ul prin cablu, deblocat, apoi *Trust*.
3. În iTunes, la dispozitiv, bifezi **Sync with this iPhone over Wi-Fi** și dai Apply. Așa AltServer poate reîmprospăta aplicațiile și fără cablu.
4. Click pe iconița AltServer → **Install AltStore** → alegi telefonul și te autentifici cu Apple ID-ul tău.
5. Pe iPhone:
   - Settings → General → VPN & Device Management → Apple ID-ul tău → **Trust**;
   - Settings → Privacy & Security → **Developer Mode** → On (telefonul repornește).
6. În AltStore:
   - tab-ul **Sources** → **+** → URL-ul sursei de mai sus;
   - Browse → „Buget” → **Free / Install**.

### 4. Update-uri și reîmprospătare
- **Update:** AltStore → **My Apps** → *Update*, când apare o versiune nouă.
- **Reîmprospătarea la 7 zile:** se face automat când PC-ul e pornit, AltServer rulează și telefonul e pe același Wi-Fi. Manual: My Apps → *Refresh All*.
- Dacă aplicația a expirat, o reîmprospătezi și pornește din nou. Datele **nu** se pierd la expirare, doar la ștergerea aplicației.

## Reguli care protejează datele
- Nu șterge aplicația ca să o reinstalezi. Folosește mereu *Update*.
- Nu schimba Apple ID-ul în AltStore și nu instala aplicația cu alt tool (SideStore, Sideloadly). Ai obține o aplicație „nouă”, cu container gol.
- Înainte de un release care conține o migrare de schemă, orchestratorul te avertizează. Atunci fă un backup manual din Gestionare → Backup și restaurare (parolă + folder setate, apoi „Fă backup acum”).

## Depanare
| Problemă | Soluție |
|---|---|
| AltServer nu vede telefonul | iTunes de pe site-ul Apple (nu Store), cablu, *Trust*, iTunes deschis o dată |
| Refresh eșuează pe Wi-Fi | PC și telefon pe același Wi-Fi, „Sync over Wi-Fi” bifat, AltServer pornit. Altfel, prin cablu |
| „Maximum number of apps” | Contul gratuit: 3 aplicații. Dezactivează sau șterge una din My Apps |
| Coduri de eroare | faq.altstore.io → Error Codes |
