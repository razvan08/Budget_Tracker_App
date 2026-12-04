# Changelog

## v0.11.2 — M8: fix-uri din folosire
- **Produse și prețuri**: un produs se poate șterge (swipe, meniul contextual sau meniul din pagina produsului), cu confirmare. Prețurile lui se șterg; bonurile și liniile lor rămân.
- **Bonuri scanate**: prețurile pe bucată nu mai ies 1 leu. Cantitatea se citește corect, iar în ecranul de verificare apare „≈ X lei / buc” când cantitatea e diferită de 1, ca să o poți corecta înainte de salvare. Prețurile greșite salvate înainte nu se corectează singure; șterge produsul afectat.
- **Apple Pay online**: plățile online nu declanșează automatizarea din Scurtături (limitare iOS, doar plățile contactless). Ghidul explică limitarea și pașii de depanare; adaugă aceste plăți din **+**.

Fără permisiuni noi. Fără migrare de date față de v0.11.1.

## v0.11.1 — M8: fix-uri din folosire
- **Proiecție final de lună** (Acasă și Bugete pe categorii): nu mai afișează cifre uriașe la început de lună.
  - apare abia din ziua 7 (până atunci scrie „Din ziua 7”);
  - abonamentele confirmate se adună o singură dată, nu se înmulțesc cu zilele lunii;
  - sub cifră e o explicație: cât vei cheltui până la final de lună dacă păstrezi ritmul de până acum.
- **Pe categorii**: atingerea unei categorii deschide direct pagina ei.
- **Notificări cu blocarea Face ID pornită**: aplicația nu mai rămâne blocată pe ecranul cu lacăt; butonul „Deblochează” funcționează întotdeauna.

Fără permisiuni noi. Fără migrare de date față de v0.11.0.

## v0.11.0 — M8: Abonamente automate și filtre salvate
- **Abonamente înregistrate automat** (pentru abonamentele trase direct de pe card, care nu declanșează automatizarea din Shortcuts):
  - în ziua plății primești o notificare „<Comerciant> · <sumă> azi”, iar cheltuiala apare în „De verificat” cu eticheta „Abonament”;
  - o confirmi din notificare sau din aplicație; dacă suma a fost alta, o editezi, iar data viitoare se așteaptă suma nouă;
  - dacă vine și o plată Apple Pay de la același comerciant (±3 zile, sumă apropiată), nu apare dublură: plata completează abonamentul;
  - se aplică doar abonamentelor confirmate în ecranul Abonamente și doar de la instalarea acestei versiuni (nu se adaugă plăți vechi);
  - se poate opri din Abonamente → „Înregistrează automat abonamentele”.
- **Filtre salvate** în Tranzacții: aplici un filtru, apoi meniul „…” → „Salvează filtrul”. Filtrele apar ca butoane deasupra listei; apăsare lungă pentru Redenumește / Șterge.
- **Export CSV pe filtru**: meniul „…” → „Exportă CSV” exportă doar tranzacțiile afișate. Fișierul nu e criptat; aplicația te avertizează înainte.

Fără permisiuni noi. Fără migrare de date față de v0.10.1.

## v0.10.1 — M8: fix-uri din folosire
- **Notificări**: atingerea unei notificări deschide aplicația, nu o mai închide.
- **Pe categorii și Tendințe**: săgeata „luna anterioară” funcționează. Ambele săgeți au zonă de atingere mai mare.

Fără permisiuni noi. Fără migrare față de v0.10.0. Dacă actualizezi direct de pe v0.9.0, se aplică migrarea V1→V2 din v0.10.0, deci fă backup înainte.

## v0.10.0 — M7: Redenumire și unire produse
Poți da produselor un nume mai bun și le poți uni când apar duplicate. Bonurile scanate după asta se potrivesc corect.

**Conține migrare de date (schema V1→V2). Înainte de update fă un backup criptat din Gestionare → Backup și restaurare: setează parola (min. 8 caractere) și folderul, apoi „Fă backup acum” și verifică să apară „Backup creat”.**

- **Redenumire produs** (Gestionare → Produse și prețuri → atinge produsul → butonul ⋯ → „Redenumește”):
  - numele vechi rămâne recunoscut, deci bonurile noi nu creează un duplicat;
  - pagina produsului arată „Recunoscut și ca: …”.
- **Unire produse** (Gestionare → Produse și prețuri):
  - glisează un produs spre stânga sau ține apăsat pe el → „Unește…”; sau din pagina produsului, ⋯ → „Unește cu…”;
  - alegi produsele, apoi vezi câte prețuri și linii de bon se mută și confirmi;
  - prețurile și liniile de bon trec pe produsul țintă, iar produsele sursă se șterg. Înainte se face automat o copie internă de siguranță (nu se poate restaura din aplicație);
  - dacă numele nou există deja la alt produs, aplicația îți propune să le unești.
- **Unirea nu are „anulare”**. Singura cale de revenire e restaurarea unui backup `.budgetbackup` făcut manual înainte (Gestionare → Backup și restaurare); pierzi ce ai adăugat după el.
- **Nu reveni la v0.9.0 după update**: versiunea veche nu deschide datele noi. Dacă s-a întâmplat, reinstalează v0.10.0 din AltStore (Update, nu Delete): datele rămân neatinse pe telefon.
- Un backup făcut în v0.10.0 și restaurat într-o versiune mai veche pierde aliasurile (numele vechi recunoscute).

Fără permisiuni noi.

- **Intern**: câmp nou `Product.aliases` (SchemaV2, ADR-0004), migrare lightweight cu test de migrare și de backup.

## v0.9.0 — M7: Polish
Aplicația e mai rapidă cu multe tranzacții și mai ușor de folosit: accesibilitate, căutare mai rapidă și limba engleză.

- **Mai rapid cu multe tranzacții** (testat pe 10.000 de tranzacții):
  - căutarea în Tranzacții e mult mai rapidă; căutarea după sumă e de aproximativ 17 ori mai rapidă;
  - lista se încarcă pe pagini, nu dintr-o dată;
  - Acasă și Tendințe citesc mai puține date.
- **Accesibilitate**:
  - VoiceOver citește bugetul („65% din buget, rămas 350,00 lei”), rândurile de tranzacții, charturile și tastatura numerică („unu”, „doi”…);
  - textul și iconițele cresc cu Dynamic Type;
  - contrast mai bun;
  - depășirea bugetului are și iconiță, nu doar culoare.
- **Animație de zoom** de la tranzacție la editare. Dispare dacă ai „Reducere mișcare” pornit (Setări → Accesibilitate → Mișcare).
- **Limba engleză**: dacă telefonul e în engleză, aplicația, widget-urile și textele permisiunilor apar în engleză. Sumele rămân în format românesc („1.234,56 lei”). Numele aplicației rămâne „Buget”.
- **Intern**: datele de test folosesc nume inventate.

Fără permisiuni noi. Fără migrare de date față de v0.8.0.

## v0.8.0 — M6: Widget-uri și Insights
- **Widget-uri**:
  - **mic** („Buget”): „Rămas azi” și inelul lunar. Fără buget setat, arată „Cheltuit luna asta”;
  - **mediu** („Buget”): inelul, rămasul pe lună și ultimele 3 cheltuieli;
  - **ecran blocat** („Buget pe ecranul blocat”): cerc, dreptunghi și rând.
  - Se actualizează singure la miezul nopții.
  - Sumele și numele comercianților sunt ascunse pe ecranul blocat. Cu blocarea Face ID pornită, sumele sunt ascunse în toate widget-urile.
  - Dacă luna s-a schimbat și n-ai deschis aplicația, widget-ul arată „Deschide aplicația”.
  - Adaugi un widget apăsând lung pe ecranul principal, apoi Editează → Adaugă widget → Buget.
  - Widget-ul de test „Contor test” a dispărut.
- **Insights luna asta** (card în Tendințe):
  - schimbări pe categorii față de luna trecută;
  - proiecția față de buget;
  - comerciantul de top, cea mai mare cheltuială și ponderea weekend-ului.
  - Cu Apple Intelligence, frazele sunt formulate natural, pe telefon. Fără el, apar texte standard.
  - Cifrele sunt mereu calculate de aplicație, nu de model.
  - În primele zile ale lunii pot apărea mai puține constatări.

Fără permisiuni noi. Fără migrare de date față de v0.7.0.

## v0.7.0 — M6 (parțial): Bugete pe categorii, abonamente, backup automat, Face ID
- **Bugete pe categorii** (Gestionare → Bugete pe categorii):
  - o limită lunară pentru fiecare categorie, cu bară de progres;
  - alertă locală la 80% și la 100%, o singură dată pe lună pentru fiecare prag.
- **Abonamente** (Gestionare → Abonamente):
  - aplicația detectează singură plățile recurente (săptămânal, lunar, trimestrial, anual) și le propune;
  - le confirmi sau marchezi „Nu e abonament”;
  - vezi costul lunar estimat și un calendar cu plățile din următoarele 30 de zile.
- **Backup și restaurare** (Gestionare → Backup și restaurare):
  - setezi o parolă (păstrată în Keychain, doar pe telefon) și alegi un folder;
  - backup-ul criptat se face automat la deschiderea aplicației, dacă au trecut 7 zile, și se păstrează ultimele 4;
  - „Fă backup acum”;
  - restaurarea cere confirmare și face înainte o copie de siguranță; cu parolă greșită, datele nu se ating.
  - Dacă alegi iCloud Drive, copia criptată se sincronizează acolo.
- **Confidențialitate**:
  - în app switcher sumele sunt ascunse mereu, inclusiv în ferestrele deschise peste ecran;
  - **Blocare cu Face ID** (Gestionare, oprită implicit): cere Face ID sau codul telefonului la deschidere și după peste 1 minut în fundal.
- **Permisiune nouă: Face ID**. Se cere doar dacă pornești blocarea.
- Pregătire pentru widget-uri: datele se scriu deja, iar widget-urile vizibile vin în versiunea următoare. Live Activity e amânată.

Fără migrare de date față de v0.6.0.

## v0.6.0 — M5: Bonuri
Scanezi bonul cu camera, iar aplicația completează singură cheltuiala și produsele de pe el.

- **Scanează bon**: buton nou în Tranzacții. Camera încadrează automat bonul. Textul se citește pe telefon, cu Apple Intelligence dacă e disponibil; altfel se folosește un cititor propriu pentru bonurile fiscale românești. Nu se folosește internetul.
- **Review editabil**:
  - comerciant, dată, total, categorie, plus linii (nume, cantitate, total) care se pot adăuga sau șterge;
  - verificare live dacă suma liniilor dă totalul;
  - etichetă „Citit cu Apple Intelligence” sau „Citit automat”.
- **Legare cu plata existentă**: dacă există deja o plată (Apple Pay sau manuală) cu aceeași sumă (±2%), în aceeași zi (±1) și la același comerciant, bonul se leagă de ea și nu se dublează cheltuiala. Când nu e sigur, aplicația propune legarea, iar tu decizi. Altfel creează o cheltuială nouă.
- **Poza bonului**: se păstrează comprimată, doar pe telefon (în containerul aplicației), și se salvează doar când apeși „Salvează”. Pozele rămase fără bon se curăță automat.
- **Produse și prețuri** (Gestionare):
  - lista produselor de pe bonuri, cu căutare;
  - detaliu cu istoricul prețului (grafic), ultimul preț față de cel anterior, minim, maxim și medie;
  - comparație pe magazine, cu „Cel mai ieftin”.
- **Din „Pe categorii”**: tap pe un comerciant arată produsele cumpărate acolo în luna aleasă.
- **Permisiune nouă: camera**. Se cere o singură dată, la prima scanare: „Folosim camera ca să scanezi bonuri. Imaginile rămân doar pe telefon.”

Fără migrare de date față de v0.5.0.

## v0.5.0 — M4: Dashboard și charturi
Aplicația se deschide acum pe Acasă, unde vezi dintr-o privire cum stai cu bugetul.

- **Tab „Acasă”**: primul tab și cel deschis implicit. Arată:
  - inelul bugetului lunar, cu suma rămasă sau „Depășit cu X”;
  - „Poți cheltui azi”;
  - „Proiecție final de lună”, cu avertismentul „Vei depăși cu X” dacă ritmul actual duce peste buget;
  - cheltuit luna asta și zilele rămase.
- **Editor de buget** (butonul „Buget”): o limită pentru fiecare lună, sau „Doar pentru luna aceasta”. Ștergerea cere confirmare. Bugetele sunt doar în lei. Haptics la salvare și la depășire.
- **„Pe categorii”** (card pe Acasă, cu top 3):
  - donut cu cheltuielile pe categorii, cu selecție prin glisare;
  - tap pe o categorie deschide subcategoriile, apoi comercianții. „Direct în X” arată doar tranzacțiile puse direct pe categoria-părinte;
  - selector de lună.
- **„Tendințe”** (card pe Acasă):
  - trend pe 6 luni;
  - comparație cu aceeași perioadă din luna trecută, cu top categorii care au crescut sau scăzut;
  - calendar heatmap al lunii;
  - grilă ore × zile ale săptămânii și bare pe zile.
- **Plățile „De verificat” nu intră în cheltuieli** până nu le confirmi.
- **Notificările Apple Pay** deschid în continuare tab-ul „Tranzacții”.

Fără migrare de date față de v0.4.0. Nicio permisiune nouă.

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
