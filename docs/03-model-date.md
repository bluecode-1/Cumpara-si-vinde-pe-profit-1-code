# Pasul 2b — Modelul de date

> Stare: **confirmat**. Specificația API corespunzătoare: [`api/openapi.yaml`](../api/openapi.yaml).

## 1. Ideea centrală: obiectul, nu anunțul

`ItemPassport` este identitatea permanentă a unui obiect fizic. `ClosetItem` și `Listing` sunt doar **stări** ale lui la un proprietar anume: ținut în dulap sau scos la vânzare. La vânzare, anunțul se închide, dar pașaportul își schimbă proprietarul și apare în dulapul cumpărătorului. De aceea `Listing.passport_id` și `ClosetItem.passport_id` trimit la aceeași înregistrare.

## 2. Diagrama entităților

```mermaid
erDiagram
    USER ||--o{ CLOSET_ITEM : "deține"
    USER ||--o{ LISTING : "vinde"
    USER ||--o{ WANTED : "caută"
    USER ||--o{ ITEM_PASSPORT : "proprietar curent"
    ITEM_PASSPORT ||--o{ PASSPORT_EVENT : "istoric"
    ITEM_PASSPORT ||--o| CLOSET_ITEM : "în dulap"
    ITEM_PASSPORT ||--o{ LISTING : "listat ca"
    CATEGORY ||--o{ LISTING : ""
    CATEGORY ||--o{ WANTED : ""
    LISTING ||--o{ BUNDLE_ITEM : "lot"
    LISTING ||--o{ LISTING_MEDIA : ""
    WANTED ||--o{ MATCH : ""
    LISTING |o--o{ MATCH : ""
    CLOSET_ITEM |o--o{ MATCH : ""
    LISTING ||--o{ CONVERSATION : "despre"
    CONVERSATION ||--o{ MESSAGE : ""
    CONVERSATION ||--o{ OFFER : ""
    CONVERSATION ||--o{ MEETING : ""
    OFFER ||--o{ OFFER_BARTER_ITEM : "troc"
    OFFER ||--o| TRANSACTION : "acceptată"
    TRANSACTION ||--|| ESCROW : ""
    TRANSACTION ||--o{ REVIEW : "max. 2"
    TRANSACTION ||--o| DISPUTE : ""
    DISPUTE ||--o{ DISPUTE_EVIDENCE : "dovezi"
    USER ||--o{ SESSION : "sesiuni"
    USER ||--o{ USER_BLOCK : "blochează"
    USER ||--o{ REPORT : "raportează"
    REPORT ||--o| MODERATION_DECISION : ""
    MODERATION_DECISION ||--o{ APPEAL : "contestații"
```

## 3. Entitățile cerute

Toate tabelele au `id uuid` (UUID v7), `created_at`, `updated_at`. Sumele sunt `bigint` în unități minore plus `currency char(3)`.

### User

| Câmp | Tip | Note |
|---|---|---|
| `phone_e164` | text, unic | Treapta 1 de verificare |
| `email`, `email_verified_at` | text, timestamptz | Treapta 2 |
| `kyc_status`, `kyc_verified_at` | enum, timestamptz | Treapta 3; documentele rămân la furnizor |
| `display_name`, `avatar_media_id`, `city` | | Profil public. `display_name` e șir gol până la onboarding; `city` e derivat de server din `home_location` (doar citire) |
| `home_location` | `geography(Point)` | Privat; folosit pentru „Aproape de tine” |
| `locale`, `currency` | `ro`/`en`, `RON`/`EUR` | |
| `seller_type` | `OCCASIONAL` / `PROFESSIONAL` | Profesioniștii au și `trader_info` (trasabilitate DSA) |
| `payout_account_ref` | text | ID-ul contului Stripe Connect |
| `status` | `ACTIVE` / `SUSPENDED` / `DELETION_PENDING` / `DELETED` | La ștergere, datele personale sunt anonimizate; tranzacțiile rămân pentru obligațiile fiscale |
| `age_confirmed_at` | timestamptz | Confirmarea vârstei minime de 18 ani (`Me.ageConfirmed`); din API 0.2 obligatorie pentru încheierea onboardingului |
| `last_sign_in_at` | timestamptz | Pentru regula numerelor reciclate: după 12 luni fără autentificare, o instalare nouă deschide contul restricționat (`DORMANT_NEW_DEVICE`) până la step-up |
| `restriction_reason`, `restriction_decision_id`, `restriction_until` | enum, → ModerationDecision, timestamptz | Expuse ca `Me.restriction` |
| `deletion_scheduled_for` | timestamptz | Sfârșitul celor 30 de zile de grație; autentificarea rămâne posibilă și ștergerea se poate anula |

Tabele asociate:

- `consent_ledger` — **doar cu adăugare**: un rând la fiecare schimbare (`purpose`, `granted`, `policy_version`, `recorded_at`, `source` = aplicație / web / suport, `ip_hash`). Starea curentă (`GET /me/consents`) se derivă din ultimul rând pe scop. `TERMS` și `PRIVACY` sunt **acceptări**, nu consimțăminte revocabile: `granted: false` pentru ele e refuzat cu `422 ACCEPTANCE_REQUIRED`; retragerea lor se face prin ștergerea contului.
- `session` — una per `verifyOtp` reușit: `installation_id`, `installation_label`, `platform`, `created_at`, `last_seen_at`, `revoked_at`. Tokenurile de acces poartă id-ul ei (`sid`); un refresh cu alt `installation_id` decât cel legat la verificare e respins.
- `refresh_token` (familie, hash, → `session`), `device` (token push, → `session`: `logout` sau revocarea sesiunii îl dezînregistrează).
- `step_up_challenge` (`method` = `EMAIL_OTP` / `KYC`, `status`, încercări, `expires_at`) — tokenul de step-up e valabil 10 minute.
- `user_block` (`blocker_id`, `blocked_id`) — cei doi nu-și pot scrie, nu-și pot face oferte și nu-și văd anunțurile sau cererile.
- `data_export` (`status`, `blob_ref`, `ready_at`) — linkul semnat de descărcare e valabil 24 h; emailul de anunț pleacă doar dacă există un email verificat.
- `notification_preference`, `tax_profile` (DAC7, criptat, creat doar la apropierea de prag).

### ItemPassport

| Câmp | Tip | Note |
|---|---|---|
| `current_owner_id` | → User | Se schimbă **doar** prin `HandoverConfirmed` |
| `category_id` | → Category | |
| `purchase_year`, `purchase_price` | int, bani | Opționale |
| `receipt_media_id` | → Media | Servit doar cu zonele sensibile acoperite |
| `selling_reason`, `selling_reason_note` | enum, text | |
| `serial_last4` | text | Ajută la detectarea obiectelor duplicate sau furate |
| `owner_count` | int | Derivat din evenimentele de transfer; identitățile foștilor proprietari nu se expun |

Vederea publică a pașaportului nu conține `serial_last4`, `purchase_price` și bonul; acestea apar doar în `ownerOnly`, returnat proprietarului curent.

`PassportEvent`: `type` (`CREATED`, `REPAIR`, `SERVICE`, `NOTE`, `OWNERSHIP_TRANSFER`), `occurred_on`, `description`, `media`, `verified` (adevărat doar pentru evenimentele scrise de sistem), `transaction_id`. Tabel **doar cu adăugare**: evenimentele nu se editează și nu se șterg.

### Closet (`ClosetItem`)

| Câmp | Tip | Note |
|---|---|---|
| `owner_id`, `passport_id` | → User, → ItemPassport | Un singur `ClosetItem` activ per pașaport |
| `title`, `attributes` | text, jsonb | |
| `condition_grade` | 1–5 | Opțional până la listare |
| `alert_on_wanted` | bool | Alertă când apare o cerere „Caut” potrivită |
| `alert_price_above` | bani | Alertă când mediana pieței depășește pragul |
| `embedding` | `vector` | Pentru potriviri și căutare vizuală |

Privat: nu apare niciodată în căutare; doar proprietarul își vede potrivirile.

### Listing

| Câmp | Tip | Note |
|---|---|---|
| `seller_id`, `passport_id`, `category_id` | | `passport_id` e nul pentru loturi |
| `kind` | `SINGLE` / `BUNDLE` | `BUNDLE` = „Golesc casa” |
| `title`, `description`, `attributes` | text, text, jsonb | Pot proveni din sugestiile AI |
| `price`, `original_price` | bani | `original_price` se setează la prima reducere automată |
| `condition_grade` | 1–5 | **Calculat** din `condition_answers` și criteriile ghidului |
| `condition_answers`, `capture_guide_version` | jsonb, int | Dovada pe care se bazează nivelul |
| `location`, `location_public` | `geography(Point)` | `location` (exact) servește doar sugestiilor de loc de întâlnire și se returnează numai proprietarului. `location_public` = centrul celulei de grilă de 300 m (1 km în localitățile sub 10.000 de locuitori); toate căutările (rază, hartă, sortare, `distanceKm` rotunjit la 0,5 km, minimum 1 km) folosesc doar această coloană |
| `accepts_barter`, `barter_wishes` | bool, text | |
| `fulfilment_options` | `MEETUP` / `COURIER` | |
| `auto_drop_percent`, `auto_drop_interval_days`, `auto_drop_floor`, `next_drop_at` | | Reducerea automată |
| `status` | `DRAFT` → `IN_REVIEW` → `ACTIVE` → `RESERVED` → `SOLD`; sau `WITHDRAWN`, `REJECTED` | `SOLD` se poate seta și manual (`mark-sold`) pentru o vânzare în afara escrow-ului, cu `buyer_user_id` opțional; atunci pașaportul **nu** se transferă și nu se pot lăsa recenzii |
| `moderation_decision_id` | → ModerationDecision | Setat la `REJECTED`; decizia se poate contesta |
| `draft_expires_at` | timestamptz | Ciornele needitate 30 de zile se șterg |
| `price.currency` | `RON` | MVP doar în lei: anunțurile, ofertele și escrow-ul resping alte monede (`422 CURRENCY_NOT_SUPPORTED`) |
| `search_vector`, `embedding` | `tsvector`, `vector` | Căutare text și vizuală |

Asociate: `listing_media` (ordine, `shot_key`), `bundle_item` (titlu, preț, stare, `sold`), `bundle_discount_tier`, `saved_listing`, `vehicle_details` (VIN, kilometraj, ITP, documente).

Indexuri: GiST pe `location_public`, GIN pe `search_vector`, HNSW pe `embedding`, parțial pe `status = 'ACTIVE'`.

### Wanted

| Câmp | Tip | Note |
|---|---|---|
| `requester_id`, `category_id` | | |
| `title`, `description`, `attributes` | | |
| `budget_max`, `min_condition` | bani, 1–5 | |
| `location`, `location_public` | `geography(Point)` | Aceeași regulă ca la anunțuri: `location` (exact) se returnează doar solicitantului (`ownerOnly`, în `getWanted`); ceilalți văd `approximateLocation` = `location_public`, centrul celulei de 300 m / 1 km, și un `distanceKm` rotunjit |
| `radius_km`, `accepts_shipping` | | |
| `status` | `OPEN` / `FULFILLED` / `CLOSED` / `EXPIRED` | Expiră implicit după 60 de zile |

O cerere „Caut” nu primește oferte direct: vânzătorul își listează întâi obiectul (de obicei din Dulap, cu `listClosetItemForSale`), apoi deschide conversația cu `listingId` și `wantedId`, iar oferta e legată de anunț.

`Match`: `wanted_id`, `listing_id` **sau** `closet_item_id`, `score`, `notified_at`, `dismissed_at`. Generat asincron la `ListingPublished`, la crearea unei cereri și la adăugarea în dulap.

### Offer

| Câmp | Tip | Note |
|---|---|---|
| `conversation_id`, `listing_id`, `from_user_id` | | |
| `cash`, `cash_payer` | bani, `BUYER` / `SELLER` | La troc, diferența poate curge în oricare sens |
| `bundle_quote_id` | → BundleQuote | Pentru loturi |
| `counter_of_offer_id` | → Offer | Lanțul de contraoferte |
| `status` | `PENDING` / `ACCEPTED` / `DECLINED` / `COUNTERED` / `EXPIRED` / `WITHDRAWN` | Expiră după 48 h |

`OfferBarterItem`: `listing_id` sau `closet_item_id` oferit la schimb. Invariant: o ofertă are bani, obiecte sau ambele; o singură ofertă `ACCEPTED` per anunț. Ofertele sunt mereu legate de un anunț (vezi Wanted). Autorul poate retrage o ofertă `PENDING` (`WITHDRAWN`).

### Transaction

| Câmp | Tip | Note |
|---|---|---|
| `offer_id`, `listing_id`, `buyer_id`, `seller_id` | | Prețul e înghețat la valoarea din ofertă |
| `fulfilment` | `MEETUP` / `COURIER` | |
| `status` | vezi mașina de stări | |
| `meeting_id` | → Meeting | |
| `carrier`, `tracking_number`, `delivered_at` | | Doar curier |
| `handover_attempts` | int | Codul de rezervă se blochează după 5 încercări greșite (`429 HANDOVER_ATTEMPTS_EXCEEDED`) |
| `dispute_id` | → Dispute | |
| `completed_at` | | Alimentează estimatorul de preț, DAC7 și contorul de impact |

```mermaid
stateDiagram-v2
    [*] --> AWAITING_PAYMENT: ofertă acceptată (cu bani)
    [*] --> AGREED: ofertă acceptată (troc, fără bani)
    AWAITING_PAYMENT --> PAID: escrow finanțat
    AWAITING_PAYMENT --> CANCELLED: anulare / expirare 24 h
    AGREED --> COMPLETED: QR scanat
    AGREED --> CANCELLED: anulare
    PAID --> COMPLETED: QR scanat (întâlnire), plata pleacă după 24 h
    PAID --> SHIPPED: AWB adăugat (curier)
    PAID --> REFUNDED: fără predare în 7 zile (sau 48 h după întâlnire)
    SHIPPED --> DELIVERED: confirmare curier
    DELIVERED --> COMPLETED: confirmare sau 48 h
    PAID --> CANCELLED: anulare înainte de predare → rambursare
    PAID --> DISPUTED
    SHIPPED --> DISPUTED
    DELIVERED --> DISPUTED
    COMPLETED --> DISPUTED: în 24 h de la predare, „nu corespunde descrierii”
    DISPUTED --> COMPLETED: decizie pentru vânzător
    DISPUTED --> REFUNDED: rambursare totală sau parțială
    COMPLETED --> [*]
    CANCELLED --> [*]
    REFUNDED --> [*]
```

Trocul fără diferență în bani sare peste plată: tranzacția începe în `AGREED` (`Escrow.status = NONE`) și se încheie tot prin scanarea QR-ului, ca ambele pașapoarte să se transfere și recenziile să fie permise.

`COMPLETED` după o predare la întâlnire înseamnă că obiectul și pașaportul au trecut la cumpărător; banii rămân `FUNDED` încă 24 h (fereastra de dispută), apoi devin `RELEASED`. O dispută deschisă în fereastră mută tranzacția în `DISPUTED` și îngheață escrow-ul (`FROZEN`).

**Cine poate anula și ce se întâmplă cu banii:**

| Stare | Cine poate anula | Banii |
|---|---|---|
| `AWAITING_PAYMENT` | Oricare parte | Nu există bani reținuți; anunțul revine `ACTIVE` |
| `AGREED` (troc) | Oricare parte | Nu există bani; anunțul revine `ACTIVE` |
| `PAID`, înainte de predare | Cumpărătorul sau vânzătorul | Rambursare integrală către cumpărător |
| `COMPLETED`, în fereastra de 24 h de după predare | Nimeni | Doar prin dispută |
| `SHIPPED`, `DELIVERED` | Nimeni | Doar prin dispută |
| `DISPUTED` | Nimeni | Decide moderatorul |

Anularea în afara acestor cazuri primește `409 CANCELLATION_NOT_ALLOWED`.

### Escrow

| Câmp | Tip | Note |
|---|---|---|
| `transaction_id` | unic | Relație 1:1 |
| `amount`, `platform_fee`, `seller_payout` | bani | |
| `provider`, `provider_payment_ref`, `provider_transfer_ref` | | Stripe: PaymentIntent și Transfer |
| `status` | `NONE` / `AWAITING_PAYMENT` / `FUNDED` / `RELEASED` / `REFUNDED` / `FROZEN` | |
| `funded_at`, `expires_at`, `auto_release_at`, `released_at` | | `expires_at` (doar întâlnire, cât timp nu s-a predat): plată + 7 zile, sau ora confirmată a întâlnirii + 48 h dacă e mai târziu; la expirare banii se rambursează automat. `auto_release_at` = predare la întâlnire + 24 h sau livrare prin curier + 48 h; pentru vânzătorii noi (primele 30 de zile sau primele 5 tranzacții) + 72 h |

Fiecare schimbare de stare se scrie și în `escrow_ledger` (doar cu adăugare), pentru audit și reconciliere cu Stripe. Un chargeback venit după eliberare se înregistrează ca sold negativ al vânzătorului și se recuperează din plățile lui viitoare (de confirmat cu Stripe și juridic, vezi Pasul 2a §6).

### Dispute

| Câmp | Tip | Note |
|---|---|---|
| `transaction_id`, `opened_by` | → Transaction, `BUYER` / `SELLER` | O singură dispută per tranzacție |
| `reason` | `NOT_RECEIVED` / `NOT_AS_DESCRIBED` / `DAMAGED` / `OTHER` | După o predare la întâlnire, doar `NOT_AS_DESCRIBED`, cu cel puțin o fotografie |
| `status` | `OPEN` → `AWAITING_RESPONSE` → `UNDER_REVIEW` → `RESOLVED` | |
| `response_due_at` | timestamptz | Termenul pentru declarația celeilalte părți |
| `outcome`, `refund_amount`, `decided_at`, `note` | `FULL_REFUND` / `PARTIAL_REFUND` / `RELEASE_TO_SELLER` | Decizia, mereu umană |

`DisputeEvidence` (doar cu adăugare): `submitted_by`, `kind` (`OPENING` / `RESPONSE` / `EVIDENCE`), text, fotografii.

### Review

| Câmp | Tip | Note |
|---|---|---|
| `transaction_id`, `reviewer_id`, `subject_id` | | Unic pe (`transaction_id`, `reviewer_id`) |
| `attributes` | set de `PUNCTUAL`, `AS_DESCRIBED`, `RESPONDS_FAST`, `CAREFUL_PACKAGING`, `FAIR_NEGOTIATION` | Fără notă numerică |
| `private_note` | text | Vizibil doar moderatorilor |

`user_badge` (derivat): `user_id`, `attribute`, `confirmations`. Insigna devine publică peste un prag minim de confirmări. `RESPONDS_FAST` se calculează și din timpii reali de răspuns din chat, nu doar din recenzii.

### Report

| Câmp | Tip | Note |
|---|---|---|
| `reporter_id` | → User | |
| `target_type`, `target_id` | `LISTING` / `MESSAGE` / `USER` / `WANTED` | |
| `reason`, `details` | enum, text | |
| `status` | `RECEIVED` / `IN_REVIEW` / `ACTION_TAKEN` / `NO_ACTION` / `APPEALED` | |

`ModerationDecision`: `target_type`, `target_id`, `decision` (`REJECTED` / `REMOVED` / `RESTRICTED` / `ACCOUNT_SUSPENDED`), `legal_or_terms_ground`, `explanation`, `automated`, `moderator_id`, `decided_at`, `until`. Aceasta este expunerea de motive cerută de DSA; se trimite utilizatorului afectat și stă la baza raportului de transparență. O decizie poate proveni dintr-o raportare, din moderarea automată la publicare (anunț `REJECTED`) sau dintr-o suspendare de cont; în toate cazurile utilizatorul afectat o poate citi (`GET /moderation-decisions/{id}`) și contesta (`POST …/appeal`), timp de 6 luni. `Appeal` leagă o contestație de decizie și este mereu rezolvată de un om. Contestarea de către reclamant rămâne pe raportare (`appealReport`).

## 4. Entități de suport

| Entitate | Rol |
|---|---|
| `Category`, `CaptureGuide` | Arborele de categorii; cadrele cerute și criteriile de stare, versionate |
| `Media`, `UploadSession` | Fișiere, blocuri primite, stare de procesare |
| `Conversation`, `Message` | Chat; `Message` păstrează textul mascat, zonele mascate și avertismentul de siguranță |
| `Meeting`, `SafeSpot`, `LocationShare` | Întâlniri, puncte sigure, link temporar de locație (`share_token` de 128 de biți, expiră odată cu partajarea, revocat la oprire; ultima poziție) |
| `PriceSample` | Proiecție denormalizată a vânzărilor finalizate, pe categorie, atribute și stare — sursa estimatorului |
| `ImpactFactor` | Factori CO₂ și deșeuri pe categorie, cu versiune de metodologie |
| `OutboxMessage`, `IdempotencyKey` | Livrare garantată a evenimentelor; reîncercări sigure. `IdempotencyKey` (`key`, `user_id`, `request_hash`, `status`, răspunsul salvat, `expires_at` = +24 h) se scrie în aceeași tranzacție PostgreSQL cu operația |
| `AuditLog` | Acțiuni ale moderatorilor și accesări de date sensibile |

## 5. Retenție (GDPR)

| Date | Păstrare |
|---|---|
| Cont șters | Anonimizare după 30 de zile de grație |
| Mesaje | 24 de luni de la ultima activitate; păstrate pe durata unei dispute |
| Tranzacții, registrul escrow | 10 ani (obligații contabile și fiscale) |
| Date DAC7 | Colectate la apropierea de prag; păstrate cât cere raportarea |
| Poziții din partajarea live | Șterse la expirarea linkului |
| Ciorne nepublicate | 30 de zile de la ultima editare (`Listing.draftExpiresAt`) |
| Chei de idempotență | 24 de ore |
| Arhive de export GDPR | Link valabil 24 h; arhiva se șterge apoi |
| Registrul de consimțăminte | Cât există contul, apoi cât cere dovada consimțământului (de validat juridic) |
| Cont neutilizat 12 luni | Rămâne activ; la o autentificare de pe o instalare nouă se deschide restricționat până la step-up |
| Decizii de moderare | Cât cere raportarea de transparență DSA |

Termenele sunt propuneri de pornire și trebuie validate juridic.

## 6. Urmări pentru clienți

Contractul API 0.1 a primit câmpuri și reguli pe care aplicațiile de onboarding nu le folosesc încă. Toate sunt opționale sau aditive, deci clienții existenți rămân compatibili; lista de mai jos e ce trebuie adăugat în aplicații:

1. **Notificare de confidențialitate pe ecranul Telefon**: o frază scurtă cu link la politica de confidențialitate, afișată înainte de trimiterea SMS-ului.
2. **Bifa de vârstă (18+)** la onboarding, trimisă ca `ageConfirmed: true` în `PATCH /me`. Trebuie livrată **înainte** ca serverul să treacă la API 0.2, când `onboardingCompleted: true` fără confirmare va fi refuzat (`422 AGE_CONFIRMATION_REQUIRED`).
3. **`installationId`** (UUID generat la prima pornire) trimis la `requestOtp`, `verifyOtp` și `refreshToken`; opțional, **atestarea** (Play Integrity / App Attest) la `requestOtp`.
4. **Coduri de eroare noi la OTP**: `OTP_ATTEMPTS_EXCEEDED` (429, utilizatorul cere un cod nou), `PHONE_NOT_SUPPORTED` (422), afișarea lui `attemptsRemaining` la `OTP_INVALID`, eventual `expiresAt` din răspunsul 202.
5. **`setConsents`**: nu trimite niciodată `granted: false` pentru `TERMS` / `PRIVACY` (`422 ACCEPTANCE_REQUIRED`).
6. **Ecrane noi după onboarding**: step-up (cod pe email sau KYC) înaintea plăților, schimbării telefonului și ștergerii contului; lista de sesiuni cu „Deconectează celelalte dispozitive”; stare restricționată (`Me.restriction`) și ștergere programată (`Me.deletionScheduledFor`, cu anulare); blocarea utilizatorilor; contestarea deciziilor de moderare.
7. **Hub-ul SignalR** se conectează cu tichet (`POST /hubs/chat/ticket`), niciodată cu tokenul de acces în URL.
8. **Pinning**: SPKI-ul cheii curente și al cheii de rezervă, cu dată de expirare la 12 luni după build (Pasul 2a §5).
