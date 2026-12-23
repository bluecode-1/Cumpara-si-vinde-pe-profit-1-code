# Pasul 4a — Fundația și fluxul de onboarding

> Stare: **implementat pe cele trei platforme, în așteptarea confirmării**. Această specificație este comună celor trei aplicații; implementările trebuie să se comporte identic.

## 1. Decizii de UX

| Decizie | Justificare |
|---|---|
| Cont doar cu numărul de telefon și cod SMS, fără parolă | Telefonul este oricum prima treaptă de verificare; o parolă ar fi un al doilea lucru de ținut minte și de furat. |
| Consimțămintele vin **după** verificarea telefonului | Până atunci nu prelucrăm nimic în afară de număr; după, le putem lega de un cont și de o versiune de politică. |
| Opționalele (marketing, analiză, AI pe fotografii) sunt debifate implicit | Cerință GDPR: consimțământul nu poate fi presupus. |
| Cerem locația cu explicație și cu alternativă manuală (alegerea orașului) | Ecranul principal este „Aproape de tine azi”; fără o zonă nu are ce arăta. Cine refuză permisiunea nu e blocat. |
| Coordonatele se rotunjesc la 2 zecimale (~1 km) înainte de trimitere | Zona de acasă nu are nevoie de adresa exactă. |
| Interesele sunt opționale și se pot sări | Ajută la colecții și potriviri, dar nu condiționăm intrarea în aplicație. |
| **Nu** cerem permisiunea de notificări la onboarding | O cerem la primul moment în care are sens (primul mesaj trimis, primul anunț publicat); rata de acceptare e mai mare și cererea are context. |
| Fluxul se poate relua | Pasul curent se păstrează local; dacă aplicația e închisă, utilizatorul revine unde a rămas. |

## 2. Ecrane

| # | Ecran | Conținut | Apel API | Trecere mai departe |
|---|---|---|---|---|
| 1 | `Welcome` | Trei afirmații despre produs, buton „Începe” | — | → 2 |
| 2 | `Phone` | Prefix fix `+40`, câmp numeric | `POST /auth/otp/request` | Număr valid și răspuns 202 → 3 |
| 3 | `Code` | 6 cifre, trimitere automată la a 6-a, buton „Continuă” pentru reîncercare, retrimitere după numărătoare inversă (`retryAfterSeconds`) | `POST /auth/otp/verify` | Tokenurile se salvează securizat. Dacă `user.onboardingCompleted` → Acasă; altfel → 4 |
| 4 | `Consents` | Termeni și Confidențialitate (obligatorii, fiecare cu link către document), trei opționale | `PUT /me/consents` | Ambele obligatorii bifate → 5 |
| 5 | `Name` | Nume afișat, 2–40 de caractere | `PATCH /me` | → 6 |
| 6 | `Location` | Explicație, „Folosește locația mea”, „Aleg orașul” | `PATCH /me` (`homeLocation`); la permisiune acordată și `PUT /me/consents` cu `LOCATION` | → 7 |
| 7 | `Interests` | Categoriile de nivel superior, selecție multiplă, „Sari peste” | `GET /categories`, `PATCH /me` (`interestCategoryIds`, `onboardingCompleted: true`) | → Acasă |

„Acasă” este, în acest pas, un ecran provizoriu cu salutul „Bună, {nume}” și butonul „Ieși din cont” (`POST /auth/logout`, apoi ștergerea sesiunii locale). Conținutul real vine în pasul 4c.

## 3. Reguli

- **Număr de telefon.** Se acceptă `07XXXXXXXX`, `7XXXXXXXX` și `+407XXXXXXXX`, cu sau fără spații (orice spațiu Unicode se elimină; doar cifre ASCII). Vectori de test comuni: `api/test-vectors/phone_number.json`. Forma trimisă este `+407XXXXXXXX` (E.164). Orice altceva afișează eroarea de validare, fără apel la server.
- **Cod.** Exact 6 cifre. Eroarea `OTP_INVALID` golește câmpul și afișează mesajul; `RATE_LIMITED` afișează mesajul și blochează retrimiterea până la expirarea numărătorii.
- **Nume afișat.** Se elimină spațiile Unicode de la capete (inclusiv NBSP), apoi lungimea se numără în puncte de cod Unicode: între 2 și 40. Fără normalizare. Vectori de test comuni: `api/test-vectors/display_name.json`.
- **Versiunea politicii** trimisă la consimțăminte: `2026-11`, citită din configurarea de build, nu dintr-o constantă în cod.
- **Orașe pentru alegerea manuală** (nume, lat, lng): București 44.43, 26.10 · Cluj-Napoca 46.77, 23.60 · Timișoara 45.76, 21.23 · Iași 47.16, 27.59 · Constanța 44.18, 28.63 · Brașov 45.65, 25.60 · Craiova 44.32, 23.80 · Galați 45.44, 28.05 · Oradea 47.05, 21.93 · Sibiu 45.80, 24.15.
- **Sesiune.** Tokenul de acces se atașează la fiecare cerere autentificată. La 401, clientul face o singură reîmprospătare (`POST /auth/refresh`), serializată între cererile concurente, apoi repetă cererea o dată. Dacă serverul respinge reîmprospătarea, sesiunea se șterge și utilizatorul ajunge la `Welcome`. Dacă reîmprospătarea eșuează din cauza rețelei, sesiunea se păstrează și se afișează eroarea de conexiune.
- **Erori.** Corpul `application/problem+json` se transformă în `AppError(code, status)`. Textul afișat vine din resursele aplicației, pe baza lui `code`; `detail` de la server nu se afișează. Fără rețea → mesajul de conexiune.
- **Accesibilitate.** Ținte de atingere de minimum 48 dp / 44 pt; etichete pentru cititoarele de ecran pe toate controalele; erorile se anunță (live region / `accessibilityAnnouncement`); niciun text cu dimensiune fixă care să nu scaleze; mod deschis și întunecat din `design/tokens.json`.

## 4. Texte (română; cheia este comună pe platforme)

| Cheie | Text |
|---|---|
| `welcome_title` | Lucrurile bune merită o a doua casă |
| `welcome_point_passport` | Fiecare obiect are un pașaport cu istoricul lui |
| `welcome_point_handover` | Plătești în siguranță și primești banii la predare |
| `welcome_point_wanted` | Spui ce cauți și primești potriviri |
| `welcome_cta` | Începe |
| `phone_title` | Care este numărul tău de telefon? |
| `phone_subtitle` | Îți trimitem un cod prin SMS ca să-ți confirmăm numărul. |
| `phone_label` | Număr de telefon |
| `phone_error_invalid` | Introdu un număr de mobil valid, de exemplu 0712 345 678. |
| `phone_cta` | Trimite codul |
| `code_title` | Introdu codul primit |
| `code_subtitle` | Am trimis un cod din 6 cifre la {phone}. |
| `code_label` | Cod de verificare |
| `code_resend` | Retrimite codul |
| `code_resend_in` | Poți retrimite codul în {seconds} s |
| `consents_title` | Înainte să continui |
| `consent_terms` | Sunt de acord cu Termenii și condițiile |
| `consent_privacy` | Am citit Politica de confidențialitate |
| `consent_marketing` | Vreau să primesc noutăți și oferte |
| `consent_analytics` | Ajut la îmbunătățirea aplicației cu date de utilizare anonime |
| `consent_ai` | Permit analiza automată a fotografiilor pentru sugestii de titlu și categorie |
| `consents_required_hint` | Primele două sunt necesare pentru a folosi aplicația. |
| `consents_optional_header` | Opțional |
| `name_title` | Cum vrei să-ți spunem? |
| `name_subtitle` | Numele apare în profilul tău și în conversații. |
| `name_label` | Nume afișat |
| `name_error_length` | Numele trebuie să aibă între 2 și 40 de caractere. |
| `location_title` | Unde ești de obicei? |
| `location_subtitle` | Îți arătăm ce e aproape de tine. Păstrăm doar zona aproximativă, nu adresa. |
| `location_use_mine` | Folosește locația mea |
| `location_pick_city` | Aleg orașul |
| `location_denied` | Nu avem acces la locație. Poți alege orașul din listă. |
| `interests_title` | Ce te interesează? |
| `interests_subtitle` | Alege câteva categorii. Le poți schimba oricând. |
| `interests_skip` | Sari peste |
| `action_continue` | Continuă |
| `action_finish` | Gata |
| `home_greeting` | Bună, {name} |
| `home_placeholder` | Ecranul principal este în lucru. |
| `action_logout` | Ieși din cont |
| `error_otp_invalid` | Codul nu este corect sau a expirat. |
| `error_rate_limited` | Prea multe încercări. Încearcă din nou peste câteva minute. |
| `error_network` | Nu există conexiune la internet. Verifică rețeaua și încearcă din nou. |
| `error_generic` | Ceva nu a mers. Încearcă din nou. |
| `action_retry` | Reîncearcă |
| `location_unavailable` | Nu am putut afla locația. Poți alege orașul din listă. |
| `loading` | Se încarcă |
| `consent_terms_link` | Citește Termenii și condițiile |
| `consent_privacy_link` | Citește Politica de confidențialitate |
| `action_open_settings` | Deschide setările |
| `error_server` | Serverul nu răspunde momentan. Încearcă din nou puțin mai târziu. |
| `error_timeout` | Conexiunea a durat prea mult. Încearcă din nou. |
| `error_session_expired` | Sesiunea a expirat. Intră din nou în cont. |
| `error_validation` | Verifică datele introduse și încearcă din nou. |

Engleza (`en`) este a doua limbă; traducerile se adaugă în fișierele de resurse ale fiecărei platforme.

## 5. Mod demonstrativ (fără backend)

Backend-ul nu este încă implementat. Ca fluxurile să poată fi rulate și testate, fiecare aplicație are, **doar în build-urile de dezvoltare**, un API simulat care răspunde cu fișierele din `api/fixtures/`:

- orice număr valid primește răspunsul de trimitere a codului;
- codul `123456` autentifică; orice alt cod întoarce `OTP_INVALID`;
- `PATCH /me` și `PUT /me/consents` păstrează modificările în memorie pe durata rulării.

Modul demonstrativ este exclus din build-urile de lansare. Testele de contract decodează aceleași fixture-uri pe toate cele trei platforme.

## 6. Ce conține fundația (comun pentru pașii următori)

| Zonă | Android | Flutter | iOS |
|---|---|---|---|
| Rețea | Retrofit + OkHttp, `AuthInterceptor`, `TokenAuthenticator` | Dio + interceptori | `APIClient` pe `URLSession`, actor de reîmprospătare |
| Stocare tokenuri | Keystore | `flutter_secure_storage` | Keychain |
| Stare locală a onboardingului | Room | Drift | SwiftData |
| Temă | Material 3 din `tokens.json`, Manrope | `ThemeData` din `tokens.json`, Manrope | Culori și fonturi din `tokens.json`, Manrope |
| Certificate pinning | `CertificatePinner`, pinuri din configurare | Validare de amprentă în adaptorul HTTP | `URLSessionDelegate` |

Pinurile reale de certificat se adaugă când există domeniul de producție; până atunci mecanismul e prezent și dezactivat pentru API-ul simulat.

## 7. Reguli de robustețe comune

Aceste reguli au fost adăugate în urma analizei de cod (`docs/IMPROVEMENTS.md`, secțiunea 1) și sunt obligatorii pe toate cele trei platforme.

### 7.1 Sesiune și tokenuri

- **Respingerea reîmprospătării.** Sesiunea se șterge doar când `POST /auth/refresh` răspunde cu `400`, `401` sau `403`. Orice alt eșec (5xx, 429, corp necitibil pe un răspuns care nu e 2xx, rețea) este tranzitoriu: sesiunea se păstrează, iar cererea inițială eșuează cu eroarea corespunzătoare. Un răspuns 2xx fără tokenuri valide se tratează tot ca tranzitoriu.
- **Un singur proprietar al sesiunii.** Salvarea, ștergerea și reîmprospătarea tokenurilor trec prin aceeași componentă, care ține un contor de generație. Ștergerea sesiunii (ieșire din cont sau expirare) crește contorul; o reîmprospătare pornită înainte își salvează rezultatul doar dacă generația nu s-a schimbat. Astfel o reîmprospătare aflată în curs nu poate reînvia o sesiune închisă.
- **Reîmprospătare anticipată.** `expiresInSeconds` se păstrează ca moment de expirare. Dacă tokenul expiră în mai puțin de 60 de secunde, clientul reîmprospătează înainte de cerere, prin același mecanism serializat. Dacă reîmprospătarea anticipată eșuează tranzitoriu, cererea pleacă cu tokenul curent.
- **Al doilea 401.** Dacă cererea repetată după o reîmprospătare reușită primește tot 401, sesiunea se șterge și utilizatorul ajunge la `Welcome`.
- **Perechea de tokenuri se salvează atomic** (o singură valoare), nu în două scrieri separate.

### 7.2 Cereri

- **`Idempotency-Key`.** Fiecare cerere `POST`, `PUT` sau `PATCH` trimite un UUID nou pentru fiecare apel logic; aceeași cheie se refolosește la repetările automate ale aceluiași apel (după 401 sau la reîncercare).
- **`Accept-Language`** se trimite la fiecare cerere, cu limba aplicației (`ro` sau `en`).
- **Reîncercări automate (Flutter, conform `docs/04`).** Doar pentru `GET` și pentru cererile cu `Idempotency-Key`; cel mult 2 reîncercări, la erori de rețea și la 502/503/504, cu pauze de 300 ms și 900 ms.

### 7.3 Limitarea ratei

- `AppError` poartă `retryAfterSeconds`, citit din antetul `Retry-After` (secunde), altfel din câmpul `retryAfterSeconds` al corpului; dacă lipsesc amândouă, se folosește valoarea implicită comună de **60 de secunde**.
- Pe `Code`, un 429 pornește numărătoarea de retrimitere cu această valoare. Pe `Phone`, un 429 dezactivează butonul „Trimite codul” până la expirarea aceleiași numărători.
- Numărătoarea se calculează dintr-un moment-limită (ceas real), nu din numărul de bătăi ale unui cronometru, ca să rămână corectă după ce aplicația a stat în fundal.

### 7.4 Ecranul `Code`

- Sub câmp există butonul „Continuă” (`action_continue`), activ când sunt introduse 6 cifre și nu e o cerere în curs. Trimiterea automată la a 6-a cifră rămâne; butonul și acțiunea „Gata” a tastaturii permit reîncercarea după o eroare de rețea sau de limitare.
- Restaurarea stării ecranului (rotire, revenire din fundal) nu retrimite codul.
- iOS: revenirea la `Phone` și apăsarea pe „Trimite codul” cu același număr, cât timp numărătoarea nu a expirat, redeschide ecranul `Code` existent fără o nouă cerere.

### 7.5 Reluare și date locale

- **Fără sesiune**, dacă există un număr de telefon salvat de cel mult 24 de ore, aplicația se deschide pe `Phone` cu numărul precompletat („înapoi” duce la `Welcome`). Altfel se deschide pe `Welcome`.
- **Numărul de telefon se șterge din stocarea locală** imediat ce codul a fost verificat. Rândurile de progres fără sesiune mai vechi de 24 de ore se șterg la pornire.
- **Reconciliere cu serverul.** La pornire, cu sesiune, dacă pasul local nu este „terminat” (sau lipsește), clientul apelează `GET /me` (limită de 5 secunde). Dacă `onboardingCompleted` este `true`, salvează local starea „terminat” și deschide Acasă. La orice eșec folosește pasul local (sau `Consents` dacă lipsește).

### 7.6 Consimțăminte

- Rândurile Termeni și Confidențialitate au fiecare un link (`consent_terms_link`, `consent_privacy_link`) care deschide documentul în browser. Adresele vin din configurarea de build; până există documentele reale se folosesc `https://profitnet.example/legal/terms` și `https://profitnet.example/legal/privacy`.

### 7.7 Locație

- „Locație indisponibilă” (servicii oprite, expirare) este o stare diferită de „permisiune refuzată” și afișează `location_unavailable`.
- La refuz permanent al permisiunii se afișează `location_denied` și butonul `action_open_settings`, care deschide setările aplicației.

### 7.8 Erori

| Situație | Text |
|---|---|
| `OTP_INVALID` | `error_otp_invalid` |
| `RATE_LIMITED` sau status 429 | `error_rate_limited` |
| `VALIDATION_FAILED` sau status 400/422 fără alt cod cunoscut | `error_validation`; pe `Name`, dacă `errors` conține `displayName`, se afișează `name_error_length` |
| `UNAUTHORIZED`, `REFRESH_TOKEN_INVALID` sau status 401 | `error_session_expired` |
| status ≥ 500 | `error_server` |
| expirarea timpului de conexiune | `error_timeout` |
| fără rețea | `error_network` |
| orice altceva | `error_generic` |

`AppError` păstrează și erorile pe câmpuri (`errors`) din corpul problemei.

### 7.9 Certificate pinning și configurarea de lansare

- Format comun al pinurilor: `sha256/<base64 al SHA-256 peste SubjectPublicKeyInfo în DER>`, identic cu cel folosit de OkHttp. Cel puțin **două** pinuri (principal și de rezervă).
- Un build de lansare **eșuează** dacă gazda API se termină în `.example` sau dacă sunt mai puțin de două pinuri. Excepția explicită `allowUnpinnedRelease` există doar pentru verificarea compilării în CI.
- Adresa API trebuie să fie `https`.

### 7.10 Diagnostic

- Fiecare aplicație are un jurnal (`AppLogger`) și un punct de legătură pentru raportarea erorilor (`CrashReporter`, implicit fără efect), plus un handler global pentru erorile neprinse.
- Nu se scriu niciodată în jurnal: numere de telefon, coduri, tokenuri, corpuri de cereri sau de răspunsuri, nume. Se scriu: tipul erorii, operația (`operationId` sau cale), statusul.
- Se consemnează cel puțin: eșecurile de decodare, de stocare securizată și de bază de date, și rezultatul reîmprospătărilor.

## 8. Starea implementării

| Platformă | Verificat aici | Neverificat |
|---|---|---|
| Android | Build de dezvoltare și de lansare (cu R8), 126 de teste unitare, lint fără erori sau avertismente, compilarea testelor Espresso | Rularea pe dispozitiv: testele Espresso, Keystore-ul real, dialogul de permisiune, TalkBack |
| Flutter | Analiză statică fără probleme, 264 de teste (unitare, de widget, de contract) | Rularea pe dispozitiv: testul de integrare, build-urile native, stocarea securizată și locația reale |
| iOS | Doar verificări de consistență prin scripturi (texte, dependențe între module, fixture-uri) | Tot: codul nu a fost compilat, pentru că nu există Swift în mediul de lucru |

Diferențe cunoscute între platforme, de aliniat:

- Textele `action_retry`, `location_unavailable` și `loading` există pe Android; Flutter are `action_retry` și un echivalent pentru `loading`; iOS nu le are încă și nu are buton de reîncercare pe ecranul de interese.
- Fără sesiune, Android și iOS redeschid la pasul de telefon cu numărul precompletat; Flutter redeschide la `Welcome`.
- Linkurile către Termeni și Confidențialitate lipsesc peste tot, pentru că documentele nu există încă.
