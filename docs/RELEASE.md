# Release și instalare pe iPhone (SideStore)

## Cum funcționează
1. Creezi un tag `vX.Y.Z`, rulezi manual workflow-ul **Release** sau dai merge unui PR cu label-ul `release`.
2. `release.yml` (runner macOS):
   - `xcodegen generate`;
   - `xcodebuild archive` fără semnare;
   - `ldid` aplică entitlements-urile;
   - `Payload/` → `Budget.ipa`.
3. IPA-ul se publică în **GitHub Releases** (`Budget.ipa`).
4. `scripts/update_source.py` actualizează `source.json` și îl publică pe branch-ul `gh-pages`.
5. SideStore vede versiunea nouă în sursă, iar tu apeși **Update** pe telefon. Aplicația e înlocuită și **datele rămân**.

## Configurare o singură dată (utilizator)
### 1. Repo public (recomandat)
GitHub → repo → Settings → General → Danger Zone → *Change visibility* → Public.
Fără asta, SideStore nu poate descărca IPA-ul. Într-un repo privat, IPA-ul îl iei manual din Actions/Releases și îl deschizi cu SideStore.

### 2. Permisiuni pentru Actions
Settings → Actions → General → Workflow permissions → **Read and write permissions**. E necesar pentru release și pentru branch-ul `gh-pages`.

### 3. GitHub Pages
Rulezi o dată workflow-ul **Release**, ca să existe branch-ul `gh-pages`. Apoi Settings → Pages → Source: *Deploy from a branch* → `gh-pages` / root.
Sursa va fi la: `https://razvan08.github.io/Budget_Tracker_App/source.json`

### 4. SideStore pe iPhone
1. Urmezi ghidul oficial de la sidestore.io (instalare inițială cu iloader/AltServer de pe Windows + pairing file + LocalDevVPN). Te autentifici doar în aplicația SideStore, cu Apple ID-ul tău gratuit.
2. Pe iPhone: Settings → Privacy & Security → **Developer Mode** → On.
3. În SideStore: tab-ul **Sources** → **+** → introduci URL-ul sursei de mai sus.
4. Instalezi „Buget” din sursă.

### 5. Update-uri
SideStore → **My Apps** → *Update* când apare. Reîmprospătarea la 7 zile se face automat în fundal, cu LocalDevVPN activ. Dacă ai uitat și aplicația a expirat, o reîmprospătezi din SideStore. Datele **nu** se pierd la expirare, doar la ștergerea aplicației.

## Reguli care protejează datele
- Nu șterge aplicația ca să o reinstalezi. Folosește mereu *Update*.
- Nu schimba Apple ID-ul în SideStore: s-ar schimba sufixul bundle ID-ului și ai obține o aplicație „nouă”, cu container gol.
- Înainte de un release care conține o migrare de schemă, orchestratorul te avertizează. Atunci fă un backup manual din Setări → Backup.
