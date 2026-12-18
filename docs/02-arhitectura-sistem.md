# Pasul 2a — Arhitectura de sistem

> Stare: **confirmat**. Decizii fixate: nume **ProfitNet**, plăți **Stripe Connect**, backend pe **tehnologie Microsoft**.

## 1. Stiva aleasă

| Zonă | Alegere | De ce |
|---|---|---|
| Runtime / framework | **ASP.NET Core pe .NET 10 (LTS)**, C# | Suport pe termen lung, performanță foarte bună pe API-uri JSON, un singur limbaj pentru API, workeri și consola de moderare. |
| Formă | **Monolit modular** (un proces API + un proces Worker, același cod) | O echipă mică livrează un MVP în 12 săptămâni fără costul operațional al microserviciilor. Modulele au granițe stricte (proiecte separate, comunicare prin evenimente), deci pot fi extrase ulterior. |
| Bază de date | **PostgreSQL 17 + PostGIS + pgvector**, pe Azure Database for PostgreSQL (Flexible Server), prin EF Core + Npgsql + NetTopologySuite | Căutarea pe rază și potrivirile „Caut” sunt interogări spațiale; PostGIS e cel mai matur motor pentru asta, iar pgvector acoperă căutarea vizuală fără un al doilea sistem. Este singura componentă al cărei motor nu e Microsoft, dar rulează ca serviciu administrat Azure. **Alternativă 100% Microsoft:** Azure SQL (tip `geography`) — vezi §6. |
| Timp real | **SignalR** + Azure SignalR Service | Chat, confirmări de citire, actualizări de ofertă, locație live. Reconectare automată și fallback de transport incluse; clienți oficiali pentru Java și Swift, pachet matur pentru Dart. |
| Cache / stare volatilă | **Azure Cache for Redis** | Doar limitări de rată (OTP, API), nonce-urile QR-ului de predare, cache-uri și prezența în chat. Cheile de idempotență **nu** stau aici, ci în PostgreSQL (vezi §4). |
| Fișiere | **Azure Blob Storage** + CDN (Azure Front Door) | Încărcarea reluabilă e nativă: clientul trimite blocuri direct în Blob (`Put Block`) cu URL semnat, serverul le asamblează. Nu avem nevoie de un server de upload separat. |
| Mesagerie internă | **Azure Service Bus** + tipar *transactional outbox* | Evenimentele (anunț publicat, escrow finanțat, predare confirmată) se scriu în aceeași tranzacție cu datele, apoi se publică. Nicio notificare sau potrivire pierdută la o cădere. |
| Căutare | MVP: **PostgreSQL** (full-text `romanian` + `unaccent`, trigram, PostGIS) în spatele `ISearchIndex`; ulterior **Azure AI Search** | La volum de MVP, un al doilea motor de căutare e cost fără beneficiu. Interfața permite mutarea fără schimbări în API. |
| AI | **Azure OpenAI** (model cu viziune) pentru sugestii de titlu/categorie/descriere; embeddings de imagine pentru căutarea vizuală | Date procesate în UE, același furnizor și aceeași facturare. Sugestiile sunt mereu editabile și cer consimțământ separat (`AI_PHOTO_PROCESSING`). |
| Notificări push | **Azure Notification Hubs** (FCM v1 + APNs) | Segmentare prin tag-uri (`topic:offers`, `city:cluj`), un singur API pentru ambele platforme. |
| Plăți | **Stripe Connect** (conturi Express, *separate charges and transfers*) în spatele `IPaymentProvider` | Banii se încasează pe platformă și se transferă vânzătorului abia la predare. Netopia se poate adăuga ca a doua implementare; contractul API are deja `provider` și `redirectUrl`. |
| Identitate | **OpenIddict** pe ASP.NET Core Identity: OTP prin SMS → JWT de 15 min + refresh token rotativ | OAuth2 standard, fără un serviciu de identitate extern. Fiecare autentificare creează o sesiune pe server (claim-ul `sid`), legată de `installationId`; reutilizarea unui refresh token vechi revocă toată familia. Operațiile sensibile cer step-up (§5). |
| KYC | Furnizor terț în spatele `IKycProvider` (candidat: Stripe Identity) | Un furnizor în minus de integrat și contractat. |
| Găzduire | **Azure Container Apps**, regiune UE; secrete în **Key Vault**; telemetrie **OpenTelemetry → Application Insights** | Scalare la zero pe staging, fără administrare de cluster. |
| CI/CD | GitHub Actions (build, teste, migrări, deploy) | Același loc cu aplicațiile mobile. |

## 2. Diagrama de sistem

```mermaid
flowchart TB
    subgraph Clients["Clienți"]
        A["Android<br/>Java · MVVM"]
        F["Flutter<br/>Dart 3"]
        I["iOS<br/>SwiftUI"]
        T["Link locație<br/>persoană de încredere (web)"]
    end

    FD["Azure Front Door<br/>WAF · TLS · CDN"]

    subgraph ACA["Azure Container Apps"]
        API["ProfitNet.Api<br/>ASP.NET Core · REST + SignalR"]
        WRK["ProfitNet.Worker<br/>joburi + consumatori evenimente"]
        ADM["ProfitNet.Admin<br/>consolă moderare (Blazor)"]
    end

    subgraph Data["Date"]
        PG[("PostgreSQL<br/>PostGIS · pgvector")]
        RD[("Redis")]
        BL[("Blob Storage")]
        SB{{"Service Bus"}}
    end

    subgraph Ext["Servicii externe"]
        ST["Stripe Connect"]
        NH["Notification Hubs<br/>FCM · APNs"]
        AI["Azure OpenAI"]
        KY["KYC"]
        SMS["SMS OTP"]
        VIN["Decodare VIN"]
    end

    A & F & I --> FD
    T --> FD
    FD --> API
    A & F & I -. "upload blocuri (URL semnat)" .-> BL
    API --> PG & RD
    API -- outbox --> SB
    SB --> WRK
    WRK --> PG & BL
    WRK --> NH & AI
    API --> ST & KY & SMS & VIN
    ST -- webhook --> API
    ADM --> PG
    BL --> FD
```

## 3. Modulele backend-ului

Fiecare modul este un proiect .NET cu propria schemă PostgreSQL. Modulele nu-și citesc reciproc tabelele; comunică prin interfețe publice și evenimente de domeniu.

| Modul | Responsabilitate | Evenimente emise (exemple) |
|---|---|---|
| `Identity` | OTP, sesiuni și tokenuri, step-up, trepte de verificare, limite, consimțăminte, dispozitive, blocări între utilizatori | `UserVerified` |
| `Catalog` | Categorii, ghiduri de fotografiere, anunțuri, loturi, salvate, ecranul principal | `ListingPublished`, `ListingSold` |
| `Passport` | Pașaport, evenimente, transfer de proprietate | `PassportTransferred` |
| `Media` | Sesiuni de upload, eliminare EXIF, transcodare, mascare zone, embeddings | `MediaReady` |
| `Pricing` | Estimator din vânzări finalizate, reducere automată | `PriceDropped` |
| `Matching` | Cereri „Caut”, Dulap, potriviri | `MatchFound` |
| `Chat` | Conversații, mesaje, mascare contacte, detecție tipare de fraudă, hub SignalR | `MessageCreated` |
| `Deals` | Oferte (bani / troc / mixt), întâlniri, puncte sigure, partajare locație | `OfferAccepted` |
| `Payments` | Tranzacții, escrow, QR de predare, livrare, dispute (dovezi, răspuns, decizie), chargeback-uri, webhook-uri Stripe | `EscrowFunded`, `HandoverConfirmed` |
| `Reputation` | Recenzii pe atribute, insigne, contor de impact | `BadgeEarned` |
| `Moderation` | Raportări, moderare automată și umană, expuneri de motive, contestații ale oricărei decizii — inclusiv respingeri automate și suspendări (DSA) | `ContentActioned` |
| `Compliance` | Export / ștergere GDPR, retenție, praguri și raport DAC7, vânzători profesioniști | `Dac7ThresholdReached` |
| `Notifications` | Preferințe, segmentare, trimitere push | — |
| `Vehicles` | VIN, checklist, documente, alertă kilometraj | `MileageFlagged` |

Structura soluției:

```
backend/
├── src/
│   ├── ProfitNet.Api/            # host: REST, SignalR, autentificare, OpenAPI
│   ├── ProfitNet.Worker/         # host: joburi programate + consumatori Service Bus
│   ├── ProfitNet.Admin/          # consolă de moderare
│   ├── ProfitNet.SharedKernel/   # Money, Result, evenimente, outbox
│   └── Modules/
│       ├── ProfitNet.Identity/   # fiecare: Domain / Application / Infrastructure / Endpoints
│       ├── ProfitNet.Catalog/
│       └── …
└── tests/                     # xUnit: unitare, integrare (Testcontainers), contract față de openapi.yaml
```

## 4. Fluxul critic: escrow cu predare prin QR

```mermaid
sequenceDiagram
    autonumber
    participant B as Cumpărător
    participant API as ProfitNet.Api
    participant S as Stripe
    participant V as Vânzător

    B->>API: POST /offers/{id}/accept (sau vânzătorul acceptă)
    API-->>B: Transaction AWAITING_PAYMENT, anunț RESERVED
    B->>API: POST /transactions/{id}/payment
    API->>S: PaymentIntent pe contul platformei
    API-->>B: parametri PaymentSheet
    B->>S: plată cu cardul (SDK Stripe)
    S-->>API: webhook payment_intent.succeeded
    API-->>B: escrow FUNDED
    API-->>V: push „Banii sunt blocați. Poți preda obiectul.”
    Note over B,V: Întâlnire la un punct sigur
    B->>API: GET /transactions/{id}/handover-code
    API-->>B: token semnat, valabil 60 s
    V->>API: POST /transactions/{id}/handover (QR scanat)
    API->>API: verifică semnătură, expirare, nonce unic, rolul vânzătorului
    API->>API: transferă pașaportul, marchează SOLD, deblochează contactele
    API-->>B: COMPLETED (plata vânzătorului peste 24 h)
    API-->>V: COMPLETED
    Note over API: fereastră de 24 h pentru dispută „nu corespunde descrierii”
    API->>S: Transfer către contul vânzătorului (minus comision)
```

Detalii de siguranță:

- **Tokenul QR** este `transactionId + nonce + expirare`, semnat HMAC pe server. Nonce-ul se consumă din Redis la prima folosire, deci o captură de ecran a QR-ului nu poate fi refolosită.
- **Cine scanează:** cumpărătorul arată, vânzătorul scanează. Cumpărătorul deține dovada plății și o prezintă doar după ce a văzut obiectul; vânzătorul nu poate elibera banii singur.
- **Cod de rezervă** din 6 cifre pentru cameră defectă sau lumină slabă. Ca să nu poată fi dictat la telefon (eliberând banii fără întâlnire), codul nu vine implicit cu QR-ul: aplicația îl cere explicit (`includeFallback=true`) abia după ce cumpărătorul confirmă avertismentul „dă codul doar față în față, după ce ai verificat obiectul”. Codul e valabil 10 minute și, dacă întâlnirea are o oră confirmată, se poate obține doar cu cel mult 2 ore înainte sau după ea. Cinci coduri greșite blochează codul de rezervă pentru tranzacția respectivă (`429 HANDOVER_ATTEMPTS_EXCEEDED`); QR-ul continuă să funcționeze.
- **Fereastra de dispută la întâlnire:** după scanarea QR-ului, plata către vânzător pleacă după 24 h. În acest interval cumpărătorul poate deschide o dispută doar pentru „nu corespunde descrierii”, cu dovezi foto. Escrow-ul rămâne `FUNDED` până la transfer.
- **Expirarea plății la întâlnire:** dacă predarea nu are loc în 7 zile de la plată (sau în 48 h după ora confirmată a întâlnirii, dacă aceasta e mai târziu), banii se rambursează automat (`Escrow.expiresAt`).
- **Livrare prin curier:** un job din `ProfitNet.Worker` eliberează escrow-ul la 48 h după livrare dacă nu există dispută; o dispută îngheață fondurile.
- **Troc fără bani:** tranzacția începe în `AGREED` (escrow `NONE`) și se încheie tot prin QR, pentru transferul ambelor pașapoarte.
- **Rambursări forțate (chargeback):** un chargeback venit după eliberarea banilor se recuperează din plățile viitoare ale vânzătorului (sold negativ în `escrow_ledger`). Vânzătorii noi (primele 30 de zile sau primele 5 tranzacții) au o rezervă: plata lor pleacă la 72 h după predare/livrare, nu la 24/48 h. Mecanismul trebuie confirmat cu Stripe (Connect, *negative balances*) și cu un jurist.
- **Idempotență:** cheile `Idempotency-Key` se păstrează în **PostgreSQL** (tabelul `IdempotencyKey`, 24 h), scrise în aceeași tranzacție cu operația pe care o protejează; Redis nu are niciun rol aici. O reîncercare cu aceeași cheie primește răspunsul original; aceeași cheie cu alt corp primește `409 IDEMPOTENCY_KEY_REUSED`, iar una încă în lucru `409 REQUEST_IN_PROGRESS`. Cheia e obligatorie pe operațiile care mișcă bani (`payment`, `handover`, `accept`, `receipt`, `cancel`, `dispute`). Webhook-urile Stripe sunt deduplicate după id-ul evenimentului, în același tabel.

## 5. Securitate și anti-fraudă la nivel de arhitectură

- **Chat:** mascarea linkurilor, IBAN-urilor, telefoanelor și emailurilor se face pe server, înainte de stocare și livrare; clientul primește textul deja mascat plus `maskedSpans`. Textul original nu ajunge niciodată la destinatar înainte de o tranzacție confirmată.
- **Detecția tiparelor de țeapă** (curier fals, plată prin link, avans) rulează sincron la trimitere, pe reguli; un clasificator se poate adăuga ulterior fără schimbări de contract (`safetyNotice`).
- **Imagini:** EXIF/GPS se elimină pe dispozitiv și încă o dată pe server. Bonurile sunt servite doar cu zonele sensibile deja acoperite; originalul nu e public.
- **Locație:** anunțurile și cererile „Caut” expun doar un punct public: centrul unei celule de grilă de 300 m (1 km în localitățile sub 10.000 de locuitori). Toate calculele de căutare — rază, dreptunghiul hărții, sortarea după distanță, `distanceKm` — folosesc punctul public, niciodată pe cel exact; `distanceKm` se rotunjește la 0,5 km, cu minimum 1 km. Astfel căutări repetate din puncte diferite nu pot triangula adresa vânzătorului. Punctul exact se păstrează doar pentru sugestiile de loc de întâlnire și nu se returnează nimănui în afară de proprietar. Zona de domiciliu se rotunjește deja pe dispozitiv.
- **Locație live:** aplicația care partajează trimite poziția prin metoda hub-ului `SendLocation(meetingId, lat, lng, accuracyMeters)` (sau prin `POST /meetings/{id}/location-share/positions`), cel mult o dată la 5 s. Persoana de încredere deschide `shareUrl` fără cont; pagina citește `GET /live/{shareToken}`. Tokenul are 128 de biți aleatori, expiră odată cu partajarea și e revocat la oprire. Pozițiile nu se păstrează după expirarea linkului.
- **Hub SignalR:** tokenul de acces nu circulă niciodată în query string. Clientul cere un tichet (`POST /hubs/chat/ticket`, o singură folosire, 60 s) și se conectează cu `?ticket=`. Ca măsură suplimentară, Front Door / WAF nu înregistrează query string-ul pe `/hubs/*`.
- **Transport:** TLS 1.3, tokenuri în Keystore / Keychain. **Certificate pinning:** pe gazda API **nu** folosim certificate administrate de Front Door (cheia lor se schimbă fără control din partea noastră); folosim un certificat propriu, a cărui pereche de chei se păstrează la reînnoire, plus o pereche de rezervă generată dinainte și ținută offline. Aplicațiile fixează SPKI-ul cheii curente și al cheii de rezervă (funcționează pe toate trei; Flutter vede doar certificatul frunză, de aceea fixăm frunza, nu un intermediar). Fiecare build conține o dată de expirare a pinilor, la 12 luni după lansare, după care pinning-ul nu se mai aplică — o aplicație veche nu poate rămâne blocată. **Procedura de rotație:** (1) se generează o nouă cheie de rezervă; (2) pinul ei intră într-o versiune a aplicațiilor; (3) abia după ce majoritatea instalărilor au acea versiune, cheia curentă se retrage și cea de rezervă devine curentă.
- **Cont și număr de telefon:** telefonul e singurul factor la autentificare, deci operațiile sensibile — configurarea plăților, schimbarea telefonului, schimbarea unui email deja verificat, ștergerea contului — cer **step-up**: un cod trimis pe emailul verificat sau o verificare KYC, valabil 10 minute (`X-Step-Up-Token`). Utilizatorul își vede sesiunile, poate închide una anume sau „toate celelalte”.
- **Numere reciclate:** un cont fără nicio autentificare în ultimele 12 luni, deschis pe o instalare nouă doar cu codul SMS, intră într-o stare restricționată (fără plăți, fără acces la conversațiile vechi) până la un step-up reușit. Dacă step-up-ul nu e posibil (noul deținător al numărului nu are emailul și actul fostului titular), utilizatorul poate porni un cont nou pe acel număr; contul vechi se închide și se anonimizează după regulile de retenție.
- **Abuz de SMS (SMS pumping):** limite pe număr (3 coduri / 15 min, 10 / zi), pe IP (20 / oră) și pe instalare (5 / oră); atestarea aplicației (Play Integrity, App Attest) e opțională în MVP, iar lipsa ei aduce limite mai stricte. În MVP trimitem SMS doar către numere românești. Fiecare cod acceptă 5 încercări și expiră în 5 minute.
- **Notificare de confidențialitate:** ecranul de introducere a telefonului afișează o notă scurtă cu link la politica de confidențialitate **înainte** de trimiterea SMS-ului, pentru că numărul e date personale.
- **Vârsta minimă:** 18 ani. Utilizatorul confirmă la onboarding (`ageConfirmed`); din API 0.2 serverul refuză încheierea onboardingului fără confirmare.
- **Blocare:** un utilizator poate bloca pe altul; cei doi nu-și mai pot scrie, nu-și pot face oferte și nu-și văd anunțurile (cerință a magazinelor de aplicații pentru chat între utilizatori).
- **Date sensibile:** CNP-ul și datele DAC7 sunt criptate la nivel de coloană, cu chei în Key Vault, și se colectează doar la apropierea de prag.
- **Limite pe trepte:** telefon → email → act de identitate; `Identity` expune limitele, `Payments` le aplică.

## 6. Decizii de confirmat și puncte de verificat

1. **Baza de date.** Confirmat: PostgreSQL administrat de Azure (PostGIS + pgvector).
2. **Numele „ProfitNet”.** Înlocuiește varianta inițială „Profit”, care se suprapunea cu publicația Profit.ro. Rămâne de făcut o verificare de marcă la OSIM/EUIPO înainte de a rezerva identificatorii din magazine. În cod folosesc `ro.profitnet.app`.
3. **Escrow și reglementare.** Ținerea banilor între plată și predare e făcută de Stripe, nu de noi, dar durata maximă de reținere (inclusiv cele 7 zile până la rambursarea automată și rezerva de 72 h pentru vânzătorii noi), recuperarea chargeback-urilor din plățile viitoare și încadrarea ca serviciu de plată trebuie validate cu Stripe și cu un jurist înainte de lansare.
4. **SMS OTP.** Furnizorul rămâne în spatele `ISmsSender`; disponibilitatea și costul pentru numere românești trebuie verificate înainte de alegere.
5. **Gazdele din `openapi.yaml`** (`api.profitnet.example`) sunt substituenți până la alegerea domeniului.
