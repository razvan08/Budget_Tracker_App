# Checklist QA manual (pe telefon)

Rulează secțiunea milestone-ului după fiecare release care îl atinge. Bifează în PR-ul de release.

## M0
- [x] Aplicația se instalează din sursa AltStore și pornește.
- [x] Contorul de pe ecranul principal crește la tap și rămâne după închiderea aplicației.
- [x] După un release nou și *Update* din AltStore, contorul are aceeași valoare.
- [ ] Widget-ul arată valoarea contorului (App Group funcțional).
- [ ] Settings → Privacy & Security → App Privacy Report: zero activitate de rețea pentru „Buget”.

## M1+
(se completează de `docs-writer` la începutul fiecărui milestone)

## M3 — Apple Pay / Shortcuts
Ghid: `docs/SHORTCUTS_SETUP.md`.
- [ ] Configurare: automatizarea Tranzacție (Apple Pay) cu „Rulează imediat”, acțiunea „Înregistrează plată” cu Sumă, Comerciant și Card legate.
- [ ] Plată mică cu Apple Pay → dialog „Sumă · Comerciant → Categorie” → tranzacția apare în Tranzacții.
- [ ] Aceeași plată repetată în 10 minute → „Plată deja înregistrată”, fără tranzacție nouă.
- [ ] Sumă nerecunoscută sau fără categorie → „De verificat: …”, iar tranzacția apare în listă (inbox-ul „de verificat” vine în task-ul următor).
- [ ] Plată cu un card care nu e în lista automatizării → nicio înregistrare.
- [ ] Apple Pay anulat (sheet închis fără plată) → nicio înregistrare și niciun dialog.
- [ ] Tranzacții: cardul „Înregistrează automat plățile Apple Pay” apare cât timp nu există nicio plată Apple Pay; „Configurează” deschide ghidul; X îl ascunde definitiv.
- [ ] Ghidul: butonul Scurtături deschide aplicația Scurtături.
- [ ] Gestionare → „Automatizare Apple Pay” arată „Ultima plată detectată” după testul de mai sus.

## M6 — Widget-uri și Insights
- [ ] Widget mic „Buget”: cu buget setat arată „Rămas azi” și inelul lunar; fără buget arată „Cheltuit luna asta”.
- [ ] Widget mediu „Buget”: inelul, rămasul pe lună și ultimele 3 cheltuieli, cu sumele egale cu cele din Tranzacții.
- [ ] Ecran blocat „Buget pe ecranul blocat” (cerc, dreptunghi, rând): sumele și numele comercianților sunt ascunse.
- [ ] Redactare: cu Face ID oprit (Gestionare) sumele apar în widget-uri; cu Face ID pornit sunt ascunse în toate widget-urile.
- [ ] StandBy: widget-urile mic și mediu se afișează corect, iar sumele respectă aceeași regulă de redactare.
- [ ] Miezul nopții: lași telefonul peste 00:00 fără să deschizi aplicația, iar „Rămas azi” arată valoarea noii zile.
- [ ] Lună nouă fără deschiderea aplicației: widget-ul arată „Deschide aplicația”; după ce deschizi aplicația, revine la date.
- [ ] Card „Insights luna asta” în Tendințe: cu Apple Intelligence frazele sunt naturale; fără el apar texte standard; cifrele sunt aceleași în ambele cazuri.
- [ ] Zilele 1–4 din lună: cardul Insights apare fără erori, cu mai puține constatări, și nu afișează cifre fără sens.
- [ ] VoiceOver: widget-urile (inclusiv ecranul blocat) și cardul Insights sunt citite cu sens, iar sumele ascunse nu se citesc.

## M7 — Polish
- [ ] Fluiditate pe lista ta reală de tranzacții (nu e nevoie de 10.000): derulare fluidă, fără pauze când se încarcă paginile.
- [ ] Căutare în Tranzacții după text și după sumă: rezultatele apar repede și sunt corecte.
- [ ] VoiceOver pe Acasă, Tranzacții și Tendințe: bugetul se citește cu procent și rest („X% din buget, rămas Y lei”), rândurile au sumă, comerciant și categorie, iar charturile au o descriere.
- [ ] VoiceOver pe tastatura numerică: cifrele se citesc („unu”, „doi”…).
- [ ] Dynamic Type la AX5 (Setări → Accesibilitate → Afișare și dimensiunea textului → Dimensiuni mai mari): textele și iconițele cresc, nu se taie, iar nicio pagină nu are scroll orizontal.
- [ ] „Reducere mișcare” pornită (Setări → Accesibilitate → Mișcare): tap pe o tranzacție deschide editarea fără animația de zoom. Oprită: animația apare.
- [ ] Telefon în engleză: aplicația și widget-urile apar în engleză; sumele rămân în format „1.234,56 lei”; numele rămâne „Buget”.
- [ ] Telefon în engleză: textele permisiunilor (cameră, Face ID) apar în engleză.
- [ ] Telefon în română: aplicația și widget-urile arată neschimbate față de v0.8.0.

## v0.10.0 — M7: Redenumire și unire produse
Înainte de update: fă backup criptat din Gestionare → Backup și restaurare: setează parola (min. 8 caractere) și folderul, apoi „Fă backup acum” și verifică să apară „Backup creat”; notează numărul de tranzacții, bonuri și produse.
- [ ] După update din AltStore, aplicația pornește, iar tranzacțiile, bonurile, produsele și sumele sunt aceleași ca înainte de update (migrarea V1→V2).
- [ ] Redenumire: pe un produs, ⋯ → „Redenumește” schimbă numele; pagina produsului arată „Recunoscut și ca: …” cu numele vechi.
- [ ] Unire: două produse → „Unește…” (din listă sau din pagina produsului) → confirmarea arată câte prețuri și linii se mută; după unire, produsul sursă dispare, iar prețurile apar la țintă.
- [ ] Bon nou cu produsul redenumit: linia se potrivește cu produsul existent după alias, fără produs duplicat în Produse și prețuri.
- [ ] Restore din backup-ul de la primul punct: Gestionare → Backup și restaurare → alege fișierul `.budgetbackup`, confirmă (aplicația face înainte o copie de siguranță); după restaurare, numărul de tranzacții, bonuri și produse revine la cel notat, dacă nu ai adăugat date între timp.
- [ ] (opțional, risc) Downgrade: instalează v0.9.0 peste datele V2 → apare ecranul de eroare la deschidere; reinstalează v0.10.0 (Update) → datele apar neschimbate.

## v0.10.1 — M8: fix-uri din folosire
- [ ] Cu aplicația închisă complet (swipe-up din app switcher), atinge o notificare de tranzacție → aplicația se deschide pe Tranzacții (inbox sau editor), fără să se închidă.
- [ ] „Confirmă” din notificare → tranzacția devine confirmată, notificarea dispare (dacă tranzacția nu poate fi confirmată direct, de ex. fără categorie, se deschide inbox-ul și notificarea rămâne). „Schimbă categoria” → inbox/editor. Alertă de buget → Acasă.
- [ ] Repetă primul punct cu blocarea Face ID pornită.
- [ ] Pe categorii, Tendințe și nivelul de produse: săgeata stângă merge în lunile anterioare, inclusiv peste an (ianuarie → decembrie); săgeata dreaptă e estompată în luna curentă.

## v0.11.0 — M8: Abonamente automate și filtre salvate
- [ ] Un abonament confirmat cu scadența azi: la deschiderea aplicației apare o singură dată în „De verificat”, cu eticheta „Abonament”; vine notificarea (la 10:00 sau imediat, dacă e deja trecut de 10:00).
- [ ] „Confirmă” din notificarea de abonament → tranzacția devine confirmată.
- [ ] Plată Apple Pay la același comerciant, cu sumă apropiată, după ce a apărut abonamentul → nu apare a doua tranzacție.
- [ ] Abonamente → oprește „Înregistrează automat abonamentele” → nu mai apar tranzacții sau notificări de abonament.
- [ ] Tranzacții: salvează un filtru, închide și redeschide aplicația → filtrul e încă acolo; redenumire și ștergere din apăsare lungă.
- [ ] „Exportă CSV” cu un filtru activ → apare avertismentul, iar fișierul conține doar tranzacțiile filtrate.

## v0.11.1 — M8: fix-uri din folosire
- [ ] Acasă: în primele 6 zile ale lunii, „Proiecție final de lună” arată „Din ziua 7”; explicația apare sub rând.
- [ ] Din ziua 7: o chirie/abonament confirmat plătit pe 1 nu umflă proiecția.
- [ ] Acasă → Pe categorii → atinge o categorie → se deschide direct pagina ei; „Înapoi” revine la listă.
- [ ] Blocare Face ID pornită, aplicația închisă → atinge o notificare → apare Face ID sau butonul „Deblochează” funcționează.
- [ ] La fel cu aplicația în fundal.

## v0.11.2 — M8: fix-uri din folosire
- [ ] Produse și prețuri → swipe pe un produs → Șterge → confirmare cu numărul de prețuri → produsul dispare; bonul lui rămâne în Tranzacții.
- [ ] Pagina unui produs → meniu → Șterge produsul → revine la listă.
- [ ] Scanează un bon cu un rând „2 BUC x …”: la verificare apare „≈ … lei / buc”; după salvare, în Produse prețul pe bucată e corect (nu 1 leu).
