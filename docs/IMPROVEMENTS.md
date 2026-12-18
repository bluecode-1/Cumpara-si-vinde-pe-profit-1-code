# ProfitNet: code analysis and improvement list

**Date:** 2026-12-16
**Reviewed:** branch `claude/c2c-secondhand-marketplace-e9xtnj` at commit `8373cb4`
(Android, Flutter and iOS clients, `api/openapi.yaml`, fixtures, `docs/01`–`06`, design tokens).

`main` contains only a one-line README, so all file paths below refer to the branch above.

## How this was produced

- Every hand-written source file in `android/`, `flutter/` and `ios/` was read, along with the OpenAPI contract, the fixtures and the docs.
- The contract was parsed mechanically: 84 operations, no dangling `$ref`s, and all 9 fixtures validate against their schemas.
- The top findings in each area were re-checked against the source after the review.
- **Nothing was built or run.** Items that depend on runtime or platform behaviour are marked *(unverified)*.
- The iOS client has never been compiled (no Swift toolchain was available when it was written). No definite compile error was found by reading, but that is not a substitute for a build.

Each item has an ID so it can be referenced in issues and commits. Severity: **High** = fix before any real users, **Medium** = fix before release, **Low** = worthwhile cleanup.

## Summary: what to do first

| # | Action | Items |
|---|---|---|
| 1 | Add CI for all three clients and the contract; get the first iOS build | X-1, I-1 |
| 2 | Stop logging users out when `/auth/refresh` returns 5xx/429 (same bug on all three clients) | X-2 |
| 3 | Stop an in-flight refresh from restoring a session after logout (all three clients) | X-3 |
| 4 | Add a retry action on the Code screen (all three clients) | X-4 |
| 5 | Make release builds fail without a real API host and certificate pins; fix Flutter release signing | X-5, F-3 |
| 6 | Fix the Wanted-location privacy leak in the contract | A-1 |
| 7 | Specify OTP abuse protection and return the retry time in 429 responses | A-3, X-6 |
| 8 | Close the escrow and dispute gaps before building step 4e | A-4 |
| 9 | Add Terms/Privacy links before collecting consent | X-7 |

---

## 1. Cross-cutting (all platforms)

> **Status (2026-12-17): implemented.** The shared rules are in `docs/06-flux-onboarding.md` section 7, and every item below is done on Android, Flutter and iOS. Exceptions:
> - **X-1:** the four CI workflows exist; whether they pass is known only after their first run on GitHub.
> - **X-16:** a decision, not code; still open.
> - **iOS:** has still not been compiled; the first `ios` CI run is its first build.
>
> Verified here:
> - Android: 353 unit tests, lint clean, R8 release build passes, release guard refuses an unconfigured build.
> - Flutter: `flutter analyze` clean, 394 tests pass.

### High

- [x] **X-1. No CI exists.** There is no `.github/` directory. `ios/ci/ios.yml` is a suggested workflow that sits where GitHub never runs it. `docs/06-flux-onboarding.md` states that a contract deviation fails CI on all platforms, which is not true today.
  - Add workflows for Android (`lint test assembleRelease` plus an emulator job), Flutter (`analyze`, `test`, `build_runner` followed by `git diff --exit-code`, builds) and iOS (move `ios/ci/ios.yml`).
  - Add a contract job: lint `openapi.yaml` (Spectral or Redocly), validate fixtures against schemas, and run the fixture/token sync checks.

- [x] **X-2. A server error on token refresh logs the user out.** All three clients treat any non-2xx refresh response as "refresh token rejected" and wipe the session. A backend outage, a 429 or a captive-portal page therefore signs everyone out.
  - Android: `android/core/network/.../TokenAuthenticator.java:73-85`
  - Flutter: `flutter/lib/core/network/auth_interceptor.dart:146-153`
  - iOS: `ios/Packages/ProfitNetKit/Sources/Networking/TokenRefresher.swift:65-70`
  - Fix: clear the session only on 400/401/403 (or a specific problem `code`, see A-8). Treat everything else as a transient failure. Add a 503 and a 429 test on each platform.

- [x] **X-3. Logout can be undone by a refresh that is in flight.** Logout clears the token store without coordinating with the refresh path, so a refresh that completes afterwards writes a fresh token pair back. The next launch finds a session.
  - Android: `TokenAuthenticator.java:60-87` with `feature/home/.../HomeRepositoryImpl.java:56-61`
  - Flutter: `auth_interceptor.dart:141-145`
  - iOS: `HomeFeature/HomeRepository.swift:38-50`, `OnboardingFeature/Data/DefaultOnboardingRepository.swift:31`, `ProfitNet/AppModel.swift:41,152`
  - Fix: route set, clear and refresh through one owner (lock or actor) with a session generation counter; save refreshed tokens only if the generation is unchanged.

- [x] **X-4. The Code screen cannot retry after a network or rate-limit error.** Verification fires only when the sixth digit is typed. After a non-`OTP_INVALID` error the digits stay in the field and there is no button, so the user must delete and retype a digit.
  - Android: `ui/code/CodeViewModel.java:81-92,125-133`, `fragment_code.xml`. Rotating the screen in this state also silently resubmits.
  - Flutter: `presentation/code_screen.dart:62-87`
  - iOS: `UI/CodeView.swift:15-48`, `UI/CodeViewModel.swift:53-61`
  - Fix: show a "Continue / Retry" action when six digits are present and no request is running; handle the keyboard's Done action.

- [x] **X-5. Release builds ship with certificate pinning off and a placeholder host, and nothing stops that.** `docs/02-arhitectura-sistem.md` requires pinning with a backup pin.
  - Android: `core/network/build.gradle:10-12` defaults to `https://api.profitnet.example/v1/` and an empty pin list; `CertificatePinnerFactory.java:22-24` returns `CertificatePinner.DEFAULT` when empty.
  - Flutter: `core/network/api_config.dart:20-26` hard-codes `CertificatePinning.disabled`; pins cannot be supplied by configuration. The mechanism pins the leaf certificate hash, so each renewal would lock out installed apps.
  - iOS: `ProfitNet/AppDependencies.swift:98` has an empty pin set. `PinningDelegate.swift:59-71` hashes the raw key bytes rather than the SPKI, so iOS pins would differ from Android's.
  - Fix: use SPKI pins in one shared format, require at least two, read host and pins per build flavour, and fail the release build when either is missing.
  - Decide first whether pinning is wanted at all for the MVP (see A-13).

### Medium

- [x] **X-6. The 429 wait time is guessed.** The 429 response carries no retry value, so each client reuses the original `retryAfterSeconds`. Android falls back to 30 s when that is 0; Flutter and iOS start a 0 s countdown, which leaves Resend enabled.
  - Android `CodeViewModel.java:31,155-159`; Flutter `code_controller.dart:123-138`; iOS `CodeViewModel.swift:113-118`.
  - Fix: add `Retry-After` to the contract (A-3), carry it in the error type, and share one default.

- [x] **X-7. Consent is recorded for documents the user cannot open.** The Terms and Privacy rows are plain labels with no links on all three platforms. This is listed as a known gap in `docs/06`, but it is a GDPR problem and should block release. Drive `policyVersion` from configuration instead of a constant.

- [x] **X-8. No `Idempotency-Key` is sent.** The contract says mutating requests accept one; no client sends it. A retried `POST /auth/otp/request` can send a second SMS. Add an interceptor on each platform. Flutter is also missing the `RetryInterceptor` that `docs/04-structura-proiect.md` lists.

- [x] **X-9. Local onboarding state is never reconciled with the server.** Start-up routing trusts local storage only. If the app dies between saving tokens and saving progress, an onboarded user is sent back through the flow.
  - Android `StartDestinationResolver.java:34-51`; Flutter `session_controller.dart:24-34` (`GET /me` is absent from `onboarding_api.dart`).
  - Fix: when the local step is not "completed", check `GET /me`.

- [x] **X-10. A lost refresh response forces a logout later.** The contract revokes the whole token family on reuse. If the refresh reaches the server but the response is lost, the next refresh is a reuse. Agree a short server-side grace window. All clients also ignore `expiresInSeconds`, so every expiry costs a failed request; refresh shortly before expiry instead.

- [x] **X-11. Display-name validation differs by platform.** Android and Flutter count code points; iOS counts grapheme clusters (`Validation.swift:48-49`), so an emoji-heavy name can pass on iOS and exceed the contract's `maxLength: 40`. Android's `strip()` does not remove NBSP while the others do. Define the rule in `docs/06`, use `unicodeScalars.count` on iOS, and add shared test vectors.

- [x] **X-12. The phone number is stored in plaintext after it is needed.** Android (`OnboardingProgressEntity.java:28-31`) and iOS (`OnboardingProgressRecord.swift:9`) keep the E.164 number in the progress row after verification and after completion. Clear it once the OTP is verified and expire abandoned rows.

- [x] **X-13. Resume behaviour differs.** With no session, Flutter restarts at Welcome with nothing saved (`pending_otp_challenge.dart:8-16`). `docs/06` says Android and iOS reopen on Phone with the number prefilled, but the Android code opens Welcome (`StartDestinationResolver.java:35-37`). Align code and spec.

- [x] **X-14. No diagnostics anywhere.** No client has logging or crash reporting, so decode, keystore and persistence failures are invisible. The good side is that no phone number, OTP or token is logged. Add a redacting logger and a crash reporter hook.

- [x] **X-15. Three sync mechanisms for shared assets.** Android copies fixtures at build time; Flutter commits copies guarded by a unit test; iOS commits two copies checked by a script that only the inactive workflow runs. Android fonts and colours are hand-copied with no check. All copies are identical today. Replace with one root sync-and-check script run in CI, and add an Android token parity test.

- [ ] **X-16. Three hand-written clients for an MVP.** Every finding in this section had to be made three times. Fixtures cover 9 of 84 operations and there is no model code generation. Decide whether all three clients are needed before feature work starts, and generate models from the contract if they are.

### Low

- [x] **X-17.** "Location unavailable" is not distinguished from "permission denied" (Flutter `location_controller.dart:51-55`; iOS shows the generic error). The spec string `location_unavailable` is missing on Flutter and iOS. No platform offers a route to system settings after a permanent denial.
- [x] **X-18.** Error mapping is narrow: validation field errors (`Problem.errors`) are parsed and dropped, and 401, 5xx and timeouts mostly show the generic message.
- [x] **X-19.** Phone normalisation treats exotic whitespace differently: a pasted number with U+202F or U+2009 is rejected on Android (`PhoneNumberNormalizer.java:15`) and accepted elsewhere.
- [x] **X-20.** Root `README.md` has no build instructions and does not say the backend is absent. No `LICENSE`, `CODEOWNERS` or `.editorconfig`. Root `.gitignore` lacks `.env`, `*.jks`, `key.properties`, `google-services.json`, `GoogleService-Info.plist`.

---

## 2. API contract and architecture

> **Status (2026-12-18): implemented in the contract and docs.** `api/openapi.yaml` grew from 84 to 107 operations. `tools/check_contract.py` now enforces the error-response rules and fails on unused components. The onboarding operations the clients use only gained optional fields and error responses.
>
> Decisions taken as defaults; reopen any that do not fit:
> - **Escrow:** a funded meetup with no handover is refunded after 7 days (or 48 h after the meeting); the seller is paid 24 h after handover, a window in which the buyer can dispute.
> - **Payment safeguards:** a rolling payout reserve for new sellers; chargebacks are recovered from future payouts (needs legal and Stripe confirmation).
> - **Account recovery:** an extra check (email code or identity verification) for payouts and phone, email or account changes; restricted access for an account dormant 12 months that signs in on a new device.
> - **Policy:** minimum age 18 (enforced from API v0.2); RON-only for the MVP.
> - **Certificates:** our own certificate key kept across renewals, an offline backup key, and pins that expire 12 months after each app release.
>
> **Client follow-ups** the contract now implies, all listed in `docs/03-model-date.md` §6:
> - privacy notice on the Phone screen;
> - 18+ checkbox;
> - `installationId` and app attestation;
> - new OTP errors;
> - hub tickets;
> - screens for the extra check, sessions, blocking, disputes and appeals.

### High

- [x] **A-1. Wanted requests expose the requester's exact location.** `Wanted` reuses `WantedInput` through `allOf` (`api/openapi.yaml:2089-2112`), so the input `GeoPoint` is returned verbatim by `searchWanted`. Listings return a rounded `approximateLocation`; Wanted does not. Split input and output schemas and add `location_public` to the data model.

- [x] **A-2. Phone OTP is the only account factor, with no recovery or step-up.** Whoever controls the number (SIM swap, recycled number) controls the account, including payout setup. There is no change-phone endpoint, session list or "log out everywhere". Require step-up for payout, phone and email changes, and add those endpoints.

- [x] **A-3. OTP abuse protection is unspecified** (`openapi.yaml:54-104`).
  - `phone` has no pattern.
  - No installation id, app attestation or captcha field, so SMS pumping is unmitigated.
  - The 202 response has no challenge expiry.
  - `verifyOtp` documents no attempt limit and no 422/429, although fixtures model both.
  - 429 has no `Retry-After`.

- [x] **A-4. The escrow flow has holes** (`docs/03-model-date.md:139-158`, `openapi.yaml:1327-1450`).
  - A funded meetup transaction (`PAID`) has no timeout; only `AWAITING_PAYMENT` expires.
  - Pure barter has no path through the state machine, and `getHandoverCode` requires a funded escrow.
  - Disputes are write-only: no dispute resource, evidence, counterparty response or outcome.
  - No dispute window after handover and no chargeback policy.
  - Nothing says who may cancel in which state.

### Medium

- [x] **A-5. Idempotency is promised but mostly undeclared.** Only 5 operations declare `Idempotency-Key`. Missing ones include `acceptOffer`, `confirmReceipt`, `cancelTransaction` and `openDispute`. Make it required on money-moving calls and specify key lifetime and the conflict response.
- [x] **A-6. Idempotency storage contradicts itself.** `docs/02` says Redis; `docs/03` defines an `IdempotencyKey` table. Use PostgreSQL in the same transaction for payments.
- [x] **A-7. No error model beyond `default`.** No operation declares 400/401/403/404. `Problem.code` is a free string; `OTP_INVALID` and `RATE_LIMITED`, which the clients switch on, exist only in fixtures. Add reusable error responses and a documented code list.
- [x] **A-8. The response for a rejected refresh is undefined** (`openapi.yaml:105-126`). The clients need a specific status and code to fix X-2.
- [x] **A-9. Logout and refresh are not device-bound.** `logout` takes no body yet claims to revoke the token family and unregister the device. Send `installationId` at verify, refresh and logout.
- [x] **A-10. Location privacy rules are inconsistent.** The home area is rounded on-device, but `ListingInput.location` uploads exact coordinates. The contract does not say whether `distanceKm` and radius filters use the exact or the public point; if exact, repeated searches can locate a seller. State that all search maths uses the public point and quantise `distanceKm`.
- [x] **A-11. Live location has no upload path** and no defined read API for the account-less viewer of `shareUrl`.
- [x] **A-12. Moderation gaps.** Appeals hang off reports, so automated rejections and suspensions cannot be appealed. There is no block-user endpoint (app stores expect one for user chat) and no minimum-age rule.
- [x] **A-13. Pinning against a managed-certificate edge is risky.** Pinning three apps against Azure Front Door without a rotation plan can lock out every installed client. Pin an intermediate with your own certificate, or skip pinning for the MVP. *(Whether managed certificates would be used is unverified.)*
- [x] **A-14. GDPR flow gaps.**
  - The phone number is collected and an SMS sent before any privacy notice.
  - `TERMS` and `PRIVACY` are modelled as revocable consents with undefined behaviour when revoked.
  - The consent store is not specified as append-only.
  - Data export is emailed, but email is optional.
  - A pending account deletion cannot be cancelled.
- [x] **A-15. Input schemas reused as output leak fields.** `ItemPassport` returns `serialNumberLast4`, `purchasePrice` and `receiptMediaId` to any viewer. `Me.onboardingCompleted`, which drives routing, is not in `required`. `interestCategoryIds` can be written but not read back.
- [x] **A-16. Constraints exist only in prose.** `confirmHandover`, `openConversation`, `proposeMeeting`, `sendMessage` and `OfferInput` all validate when empty. Express them with `oneOf`/`anyOf`.
- [x] **A-17. Offers assume a listing; cash deals have no path.** There is no withdraw-offer endpoint despite a `WITHDRAWN` status, no "mark sold outside escrow" endpoint, and in-app calling promised in `docs/01` is absent from the contract.
- [x] **A-18. Mixed currencies are not handled.** Price filters carry no currency while listings may be RON or EUR. Make the MVP RON-only or add a currency filter and a conversion rule.
- [x] **A-19. The fallback handover code can be read out over the phone**, releasing escrow without a meeting. Gate it behind an explicit buyer confirmation and document a lockout error code.
- [x] **A-20. The access token travels in the SignalR query string** (`openapi.yaml:18-19`) and will land in edge logs. Issue a short-lived hub ticket instead.

### Low

- [x] **A-21.** `visualSearch` returns a page but takes no `cursor`/`limit`; seven inline page objects are duplicated; `quietHours` has no time pattern or timezone.
- [x] **A-22.** `/kyc/sessions` is tagged Auth; no versioning policy; fixtures have `displayName: ""` while `MeUpdate` requires `minLength: 2`; `docs/04` lists `backend/` and `.github/workflows/`, neither of which exists.

---

## 3. Android (`android/`)

> **Status (section 3):** AN-1..AN-16 implemented in commit `b0c3fef`. Notes:
> - AN-4: the navigation helper lives in a new `core:navigation` module (`SafeNavigation`), since `core:common` is pure Java.
> - AN-7: `verification-metadata.xml` was generated while Maven Central was rate-limiting two Robolectric jars; their checksums come from Maven Central's published `.sha256` files. Regenerate on a machine with full network access and diff.
> - AN-8: compile/target SDK 36; AGP stays on 8.13.2 (latest 8.x). Moving to AGP 9, Hilt 2.61 and androidx.core 1.20 (needs SDK 37) is left for a separate change. `NewerVersionAvailable` stays off because it queries the network during lint.
> - AN-9: the Robolectric tests (`AndroidDeviceLocationProviderTest`, `OnboardingProgressDaoTest`) have not yet run against SDK 36 here because of the same rate limit; CI must confirm them.
> - AN-16: the button styles were not merged, because each variant needs its own Material parent.

### Medium

- [x] **AN-1. "Use my location" may always fail on older Android** *(unverified on device)*. `AndroidDeviceLocationProvider.java:38-42,81-93` queries GPS and PASSIVE providers with only coarse permission; a `SecurityException` from one provider discards a usable network fix. Catch per provider.
- [x] **AN-2. Unchecked Keystore exceptions are not handled.** `KeystoreTokenStore.java:92,123` catches only `GeneralSecurityException`; `ProviderException` on a broken device would crash a background thread. When encryption fails, `save()` silently keeps a memory-only session.
- [x] **AN-3. A session-expired event can be dropped.** `MainActivity.java:57-61` consumes the event before checking `graphSet`. Progress cleanup lives in a ViewModel-scoped listener, so it is skipped when no Activity is alive.
- [x] **AN-4. Double-tap on Welcome crashes.** `WelcomeFragment.java:32-34` navigates straight from the click listener; a second tap throws `IllegalArgumentException`. Add a safe-navigate helper.
- [x] **AN-5. Process death loses in-screen state.** Consents and Interests selections live only in `MutableLiveData`; the resend countdown restarts from the full duration. Use `SavedStateHandle` and a deadline timestamp.
- [x] **AN-6. Debug builds cannot reach a real backend.** `debug/.../DemoModule.java:33-39` installs the fake unconditionally. Add a staging flavour or a build flag.
- [x] **AN-7. No supply-chain pinning.** `gradle-wrapper.properties` has no `distributionSha256Sum`; no dependency verification or locking.
- [x] **AN-8. Dependency freshness checks are disabled.** `profitnet.android-base.gradle:24` turns off `GradleDependency`, `NewerVersionAvailable` and `OldTargetApi`. Pinned versions (okhttp 4.12.0, retrofit 2.11.0, target SDK 35) are probably behind *(not checked against current releases)*. Re-enable as warnings and add Renovate or Dependabot.
- [x] **AN-9. Test gaps.** No tests for `ConsentsViewModel`, `NameViewModel`, `LocationViewModel`, `InterestsViewModel`, `MainViewModel`, the repositories, the location provider or the DAO. The instrumented tests have never been run. Espresso covers the happy path only.

### Low

- [x] **AN-10.** `ApiCaller.java:37-52` claims nothing is thrown but lets `RuntimeException` through.
- [x] **AN-11.** The city picker is a raw `AlertDialog` (`LocationFragment.java:84-87`), lost on rotation.
- [x] **AN-12.** Home shows "Bună, " with an empty name (`HomeFragment.java:49`).
- [x] **AN-13.** No `FLAG_SECURE` on phone/OTP screens and no `android:localeConfig`.
- [x] **AN-14.** `/categories` is cacheable but no OkHttp `Cache` is configured, so Interests fails offline.
- [x] **AN-15.** Background work is never cancelled; a location fix can hold one of four threads for 10 s.
- [ ] **AN-16.** Duplicated navigation and executor boilerplate across ViewModels; unused `okhttp-logging`, `MeApi.listConsents`, `AuthSession.isNewUser()`.

---

## 4. Flutter (`flutter/`)

> **Status (section 4):** F-1..F-16 implemented in commit `2eb7608`; F-1, F-2, F-4, F-6 (header), F-7, F-8 and F-9 (deadline) were already done in section 1 and gained extra tests. Notes:
> - F-3: release signing comes from `android/key.properties` or `PROFITNET_KEYSTORE_*` env vars; without them a release build fails unless `profitnet.allowDebugSigning=true` (CI smoke builds only). No flavours; environments use `--dart-define`.
> - F-6: syncing the account `locale` via `PATCH /me` is not done on any platform (spec 7.2 requires only the header).
> - F-15: launcher icons and splash are not done, because `design/` has no artwork yet.
> - F-16: core keeps only a string step key; the `OnboardingStep` enum lives in the onboarding feature.
> - Not verified here: iOS build (project file, `InfoPlist.strings`, `PrivacyInfo.xcprivacy`) and the integration test on a device.

### High

- [x] **F-1. The app can hang on the launch screen.** `session_controller.dart:24-39,65-72`: `restore()` swallows a read error and calls `signOut()`, which has `try/finally` but no catch. If clearing also throws, `runApp` is never reached (`bootstrap.dart:12`). Make `restore()` catch everything and always start the app.
- [x] **F-2. A storage failure leaves every step stuck on a spinner.** All controllers catch only `AppError`, but the same `try` awaits secure-storage and database writes that throw other types (`code_controller.dart:75-90`, `consents_controller.dart:69-82`, `name_controller.dart:53-63`, `location_controller.dart:89-102`, `interests_controller.dart:92-99`, `home_controller.dart:34-40`). Wrap persistence errors into `AppError` or add a catch-all.

### Medium

- [x] **F-3. The Android release build is signed with the debug key** (`flutter/android/app/build.gradle.kts:34-36`). The namespace `ro.profitnet.profitnet` also differs from the application id `ro.profitnet.app`. Add a real signing config and flavours.
- [x] **F-4. The token pair is stored under two keys, non-atomically** (`token_store.dart:47-50`). A crash between writes pairs a new access token with an old refresh token, which later triggers family revocation. Store one JSON value.
- [x] **F-5. Fixture JSON ships in release bundles** (`pubspec.yaml:47-50`). The fake interceptor itself is correctly excluded.
- [x] **F-6. `Accept-Language` is never sent** and `locale` is not synced (`dio_provider.dart:48-55`). English users get Romanian category names.
- [x] **F-7. No global error handling** (`bootstrap.dart:9-19`): no `FlutterError.onError`, `PlatformDispatcher.onError` or zone guard.
- [x] **F-8. Generated code is committed with no freshness check.** 47 `*.g.dart`/`*.freezed.dart` files plus l10n output. Verify in CI or stop committing them.

### Low

- [x] **F-9.** The resend countdown counts timer ticks, so it stalls in the background *(unverified at runtime)*; input is not locked while resending.
- [x] **F-10.** `ref.read` after an async gap in `location_screen.dart:19-28`; the wrong button shows the spinner at `:46-52`.
- [x] **F-11.** Secure storage uses default Android options and there are no data-extraction rules *(defaults unverified)*.
- [x] **F-12.** Drift has only `onCreate`; add schema dumps and migration tests before the second table.
- [x] **F-13.** Localisation: the iOS location usage string is Romanian-only; `codeResendIn` has no plural form; `ConsentPurpose.location` maps to an empty label.
- [x] **F-14.** Test gaps: token store, location permission mapping, pinning, bootstrap, storage-failure paths; integration test covers the happy path only.
- [x] **F-15.** Release hardening not wired: `--obfuscate --split-debug-info`, launcher icons, splash, iOS privacy manifest.
- [x] **F-16.** `OnboardingStep` lives in `core/session`, so features must edit core to add steps.

---

## 5. iOS (`ios/`)

### High

- [ ] **I-1. Never compiled, never run.** Move `ios/ci/ios.yml` to `.github/workflows/` and treat the first run as the compile check. Constructs to watch on that first build:
  - the hand-written `ModelActor` conformance in `Persistence/OnboardingProgressStore.swift:11-19`
  - the `@MainActor` `NSObject` subclass with `nonisolated` delegate methods in `Data/CoreLocationProvider.swift`
  - properties named `background` and `border` passed to same-named modifiers in `DesignSystem/Components.swift:37-38`
  - whether XcodeGen picks up the `.xcstrings` catalogs as resources

### Medium

- [ ] **I-2. A pinning failure will be swallowed silently once pins are on** *(unverified at runtime)*. `HTTPTransport.swift:21-24` maps `URLError.cancelled` to `CancellationError`, which every view model ignores; a pin mismatch cancels the challenge, so buttons would do nothing. Throw `CancellationError` only when the task is actually cancelled.
- [ ] **I-3. Going back to Phone always requests a new code** (`PhoneViewModel.swift:37-59`, `OnboardingCoordinator.swift:96-105`). That likely hits the rate limit and strands the user away from a still-valid challenge. Re-open the existing code screen when the phone is unchanged.
- [ ] **I-4. Start-up routing and real repositories are untested.** `AppModel.swift:32-122` is in the app target, which has no unit tests; view-model tests use a fake repository. Move `AppModel` into the package.
- [ ] **I-5. No privacy manifest.** The app uses `UserDefaults` and collects phone and location. Add `PrivacyInfo.xcprivacy`.
- [ ] **I-6. Loading states are hidden from VoiceOver** (`Components.swift:103-104` and the step views). The spec strings `loading`, `action_retry` and `location_unavailable` are missing; a failed category load has no retry.
- [ ] **I-7. An unknown enum value from the server breaks sign-in.** `Core/Models.swift:59-68,201-213` decodes `VerificationTier`, `SellerType` and `Currency` strictly. Add an `.unknown` fallback, as Flutter does.
- [ ] **I-8. String catalog parity is not tested.** All 44 keys are present in ro and en today, but a missing key would silently show the raw key. Add a test and move the catalog into the package (`Bundle.module`).

### Low

- [ ] **I-9.** A second 401 after refresh leaves the user on an authenticated screen with a generic error (`APIClient.swift:59-74`).
- [ ] **I-10.** Keychain read errors are treated as "no session" via `try?` (`TokenRefresher.swift:81-84`).
- [ ] **I-11.** Keychain accessibility could be `WhenUnlockedThisDeviceOnly`; updates never refresh the attribute (`KeychainTokenStore.swift:69`).
- [ ] **I-12.** Digit checks may accept keycap emoji or digit-plus-combining-mark *(unverified)* (`Validation.swift:36-38,66,70`).
- [ ] **I-13.** Progress saves are unordered fire-and-forget tasks (`OnboardingCoordinator.swift:138-143`).
- [ ] **I-14.** Location requests have no timeout or cancellation; add `NSLocationDefaultAccuracyReduced`.
- [ ] **I-15.** The location consent is skipped when permission was granted but the user then picked a city (`LocationViewModel.swift:48-56,73`).
- [ ] **I-16.** No SwiftData `VersionedSchema`; a store-open failure falls back to memory with no log.
- [ ] **I-17.** Strict concurrency is off (`project.yml:20`, `Package.swift`). Enable it and fix the warnings; `StubURLProtocol.swift:37-38` will be flagged.
- [ ] **I-18.** Keychain tests skip silently on any error, so CI can pass with no coverage.
- [ ] **I-19.** UI tests: three only; nothing on resume, returning user, permissions, English or accessibility audit.
- [ ] **I-20.** Removal of the demo fixture bundle from Release depends on an untested bundle name (`project.yml:47-56`). Assert its absence in CI.
- [ ] **I-21.** `docs/04` and `ios/README.md` disagree on whether `swift test` works; no app icon, `DEVELOPMENT_TEAM` or `ITSAppUsesNonExemptEncryption`.

---

## 6. What is already good

Worth keeping as the code grows:

- **Token refresh** is single-flight on every platform, with a "token already rotated" short-circuit, one retry only and a separate refresh client. Concurrency is tested.
- **No PII is logged** anywhere, and server `detail` text is never shown to users.
- **The demo API cannot reach release code**: debug-only source set on Android, `kReleaseMode` guards on Flutter, `#if DEBUG` on iOS.
- **Token storage** is sound: Android Keystore AES-GCM with backups disabled, iOS device-only Keychain with a first-launch wipe.
- **Location privacy on the client**: coarse permission only, coordinates rounded before leaving the device.
- **The contract is mechanically clean**: no dangling refs, consistent cursor pagination, one `Money` type in minor units, enums matching the data model, fixtures that validate.
- **No secrets are committed.**
- **Accessibility is treated as a requirement**: live-region errors, minimum tap targets, text-scale and contrast tests on Flutter, token contrast at 4.5:1 in both themes.
- **`docs/06` is honest** about what was and was not verified per platform.
