# Apple Pay → Buget (Scurtături)

După configurare, fiecare plată contactless (cu telefonul sau ceasul la terminal) făcută cu Apple Pay cu cardurile alese se înregistrează singură în aplicația Buget. Acțiunea rulează în fundal, fără să deschidă aplicația, și afișează un dialog scurt, de exemplu:

- „45,99 lei · Lidl → Supermarket” — plata e înregistrată și categorisită.
- „De verificat: …” — plata e înregistrată, dar îi lipsește categoria sau suma nu s-a putut citi. Vezi [Depanare](#depanare).
- „Plată deja înregistrată” — aceeași plată a fost deja înregistrată în ultimele 10 minute.

Ghidul e pentru iPhone cu iOS 26. Numele din iOS pot varia ușor între versiuni; dacă nu găsești un nume, caută cuvântul din paranteză (engleză).

## Ce ai nevoie
- Aplicația **Buget** instalată din AltStore, pe o versiune care include automatizarea Apple Pay.
- Ai deschis aplicația Buget cel puțin o dată după instalare sau update.

## Configurare pas cu pas

### 1. Creezi automatizarea
1. Deschide aplicația **Scurtături** (*Shortcuts*).
2. Apasă tabul **Automatizare** (*Automation*).
3. Apasă **+** sau **Automatizare nouă** (*New Automation*).
4. Alege **Tranzacție** (*Transaction*). Selectează cardurile din Apple Pay pentru care vrei înregistrare. Lasă **Când ating** (*When I Tap*).
5. Apasă **Înainte** (*Next*).
6. Alege **Rulează imediat** (*Run Immediately*). Opțional, dezactivează **Notifică la rulare** (*Notify When Run*), ca să nu primești o notificare la fiecare plată. Apasă **Înainte** (*Next*).
7. Apasă **Automatizare nouă goală** (*New Blank Automation*).

### 2. Adaugi acțiunea Buget
1. Apasă **Adaugă acțiune** (*Add Action*).
2. Caută „Buget” și alege **Înregistrează plată** (*Log payment*). Acțiunea are trei parametri.

### 3. Legi parametrii
1. **Sumă** (*Amount*) — obligatoriu. Apasă câmpul și alege **Intrare scurtătură** (*Shortcut Input*), apoi **Sumă** (*Amount*).
2. **Comerciant** (*Merchant*) — apasă câmpul și alege **Comerciant** (*Merchant*) din intrarea scurtăturii.
3. **Card** — apasă câmpul și alege **Nume** (*Name*) sau **Card**, după ce variante îți oferă iOS-ul.
4. Apasă **Gata** (*Done*) ca să salvezi automatizarea.

### 4. Testezi
1. Fă o plată mică cu Apple Pay, cu unul dintre cardurile alese.
2. Ar trebui să apară dialogul de confirmare (de exemplu „45,99 lei · Lidl → Supermarket”).
3. Deschide Buget → **Tranzacții** și verifică plata. Dacă a apărut, configurarea e gata.

## Automatizare Apple Pay în aplicație
În Buget, tabul **Gestionare** → **Automatizare Apple Pay** repetă pașii de mai sus și arată **Ultima plată detectată**, ca să vezi dacă automatizarea a rulat.

## Ce se întâmplă cu datele
- Totul rămâne **local**, pe telefon. Aplicația nu trimite nimic pe internet, nici pentru sumă, comerciant sau card.
- Acțiunea scrie direct în baza de date a aplicației Buget. Nu există servere și nu există conturi.

## Depanare

**Acțiunea „Înregistrează plată” nu apare la căutare.**
Deschide aplicația Buget o dată, după instalare sau după fiecare update din AltStore. Apoi caută din nou.

**Dialogul spune „De verificat: …”.**
Plata e salvată, dar fie nu are categorie, fie suma nu s-a putut citi. Setează categoria implicită a comerciantului: în Buget, **Gestionare** → **Comercianți** → alege comerciantul → **Categoria implicită**. Pentru plățile următoare, categoria se va propune automat.

**Plata apare de două ori.**
Automatizarea a rulat de două ori. A doua rulare e ignorată dacă vine în mai puțin de 10 minute de la prima, iar dialogul spune „Plată deja înregistrată”. Dacă plata chiar e dublă (două achiziții reale), adaugă-o manual din **+**.

**Automatizarea a fost lăsată pe ecran, dar acum eșuează.**
Contul gratuit Apple expiră aplicațiile sideloaded după 7 zile. AltServer le reîmprospătează automat, dar dacă aplicația a expirat, acțiunea nu mai poate rula. Automatizarea rămâne configurată. Deschide **AltStore** pe telefon → **My Apps** → **Refresh** (numele pot varia), apoi încearcă din nou.

**O plată contactless nu a fost înregistrată.**
Automatizarea rulează doar la plățile contactless. Verifică, în ordinea de mai jos:
1. Nu selecta categorii sau filtre în automatizare; lasă toate opțiunile. Un filtru pe categorie (de exemplu „Mâncare și băuturi”) poate împiedica rularea.
2. În **Scurtături** → **Automatizare**, verifică să fie pornită și să aibă cardul corect selectat.
3. Pentru diagnostic, activează **Notifică la rulare** (*Notify When Run*). Dacă la plată nu apare nimic, automatizarea nu a pornit.
4. Pe unele telefoane a ajutat dezactivarea rezumatului de notificări pentru Wallet: **Setări** → **Notificări** → **Wallet** → dezactivează **Rezumat programat** (*Scheduled Summary*). Raportare anecdotică, nu e garantat.
5. Verifică în AltStore că aplicația Buget nu a expirat (vezi intrarea de mai sus).
6. Dacă plata apare în Wallet mult după ce ai plătit, banca a trimis-o târziu, iar automatizarea poate expira înainte să ruleze.

Pentru plățile care au rămas neînregistrate, adaugă-le manual din **+**.

## Limitări
- **Plățile online** cu Apple Pay (în site-uri și aplicații), cu cardul fizic sau cu alt portofel nu sunt înregistrate automat. Este o limitare iOS: automatizarea „Tranzacție” se declanșează doar la plățile contactless. Adaugă aceste plăți manual din **+**.
- **Rambursările** nu sunt înregistrate automat încă.
- **Siri** nu înțelege româna. Dacă folosești comenzi vocale pentru acțiune, frazele sunt în engleză.
- Automatizarea rulează doar pentru cardurile pe care le alegi la configurare. Un card nou trebuie adăugat manual în automatizare.
