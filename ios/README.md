# ProfitNet for iOS

Native iOS app (Swift, SwiftUI, iOS 17+). This step contains the foundation
(networking, session, storage, theme) and the onboarding flow described in
[`docs/06-flux-onboarding.md`](../docs/06-flux-onboarding.md).

## Layout

```
ios/
├── project.yml                  # XcodeGen description of ProfitNet.xcodeproj (the project is generated, not committed)
├── ProfitNet/                   # thin app target: composition root, RootView, Info.plist, string catalogs
├── ProfitNetUITests/            # XCUITest, runs against the demo API
├── Packages/ProfitNetKit/       # local Swift package, one target per module
│   ├── Sources/
│   │   ├── Core/                # AppError, Money, GeoPoint, models, validators, AppLogger / CrashReporter (Foundation only)
│   │   ├── Networking/          # APIClient, Endpoint, SessionManager (session owner actor), PinningDelegate, TokenStore
│   │   ├── SecureStorage/       # KeychainTokenStore
│   │   ├── Persistence/         # SwiftData model + store for the onboarding progress
│   │   ├── DesignSystem/        # Livadă colours, Manrope, text styles, buttons, fields, L10n keys
│   │   ├── FakeAPI/             # demo API (URLProtocol), compiled only in DEBUG
│   │   ├── OnboardingFeature/   # Domain/ Data/ UI/ for the seven onboarding steps
│   │   └── HomeFeature/         # provisional home screen (greeting + logout)
│   └── Tests/                   # XCTest per module
├── Scripts/sync-fixtures.sh     # copies api/fixtures, api/test-vectors, design/fonts and design/tokens.json into the package
└── ci/ios.yml                   # suggested GitHub Actions workflow (move to .github/workflows/)
```

Dependencies between modules (enforced by the compiler):

```
Core ◄── Networking ◄── SecureStorage
Core ◄── Persistence
DesignSystem, FakeAPI            (no dependencies)
OnboardingFeature, HomeFeature ──► Core, Networking, Persistence, DesignSystem
```

There are no third-party dependencies.

## Requirements

- Xcode 15.3 or newer (Swift 5.9+, iOS 17 SDK)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## Generate the project and run

```sh
cd ios
brew install xcodegen
xcodegen generate
open ProfitNet.xcodeproj
```

Select the `ProfitNet` scheme and an iOS 17+ simulator, then Run.

Run `xcodegen generate` again whenever `project.yml` changes or files are
added to or removed from `ProfitNet/` or `ProfitNetUITests/`. Files inside the
package are picked up automatically.

## Demo mode (fake API)

The backend does not exist yet. In **debug builds** the app can answer every
request in-process from the files in `api/fixtures`:

- enable with the launch argument `-FAKE_API 1` or the environment variable
  `FAKE_API=1` (the generated `ProfitNet` scheme passes `-FAKE_API 1` on Run);
- any valid phone number receives a code; the code `123456` signs in, any
  other code returns `OTP_INVALID`;
- `PATCH /me` and `PUT /me/consents` keep their changes in memory until the
  app process ends.

`-RESET_STATE 1` (debug builds only) deletes the stored session and the saved
onboarding progress at launch; the UI tests use it.

The fake API sources are wrapped in `#if DEBUG`, and a build phase removes the
fixture bundle from Release builds, so nothing of the demo mode ships. Without
`-FAKE_API` the app talks to the base URL from the `API_BASE_URL` build setting
in `project.yml` (placeholder hosts for now).

## Build configuration

These build settings of the `ProfitNet` target (`project.yml`) reach the app
through `Info.plist` and are read by `AppConfiguration`
(`ProfitNet/AppDependencies.swift`):

| Build setting | Info.plist key | Meaning |
|---|---|---|
| `API_BASE_URL` | `APIBaseURL` | API base URL, per configuration (Debug / Release) |
| `API_PINS` | `APIPins` | certificate pins, space separated, `sha256/<base64 SHA-256 of the DER SubjectPublicKeyInfo>` (the OkHttp format); empty disables pinning |
| `POLICY_VERSION` | `PolicyVersion` | policy version sent with every consent (`2026-11`) |
| `LEGAL_TERMS_URL`, `LEGAL_PRIVACY_URL` | `LegalTermsURL`, `LegalPrivacyURL` | documents linked from the Consents screen (placeholders on `profitnet.example`) |
| `ALLOW_UNPINNED_RELEASE` | — | `YES` skips the release check below; only for the CI compile check |

A pin can be computed from a certificate with:

```sh
openssl x509 -in cert.pem -pubkey -noout | openssl pkey -pubin -outform der \
  | openssl dgst -sha256 -binary | openssl enc -base64   # prefix the result with sha256/
```

The "Verify release configuration" build phase fails a **Release** build when
the API URL is not `https`, its host ends in `.example`, or there are fewer than
two pins (primary and backup), unless `ALLOW_UNPINNED_RELEASE=YES`
(docs/06 §7.9). Every configuration fails without `POLICY_VERSION`. Today's
placeholder values therefore make a plain Release build fail on purpose; CI
passes `ALLOW_UNPINNED_RELEASE=YES` to check that Release compiles.

## Shared files

`api/fixtures/*.json`, `api/test-vectors/*.json`, `design/fonts/*` and
`design/tokens.json` are the source of truth for all three platforms. The
package needs copies of them as resources (the test vectors go to
`Tests/CoreTests/TestVectors`):

```sh
ios/Scripts/sync-fixtures.sh          # copy
ios/Scripts/sync-fixtures.sh --check  # verify the copies are up to date (CI)
```

Run the script after changing any of those files and commit the result.

## Tests

The package declares iOS as its only platform, so `swift test` (which builds
for macOS) does **not** work. Use `xcodebuild` with a simulator:

```sh
# Unit tests of all modules
cd ios/Packages/ProfitNetKit
xcodebuild -list                       # shows the scheme name: ProfitNetKit or ProfitNetKit-Package
xcodebuild test -scheme ProfitNetKit \
  -destination 'platform=iOS Simulator,name=iPhone 16,OS=latest'

# App build + UI tests
cd ios
xcodegen generate
xcodebuild test -project ProfitNet.xcodeproj -scheme ProfitNet \
  -destination 'platform=iOS Simulator,name=iPhone 16,OS=latest'
```

In Xcode: open `Packages/ProfitNetKit/Package.swift` to run the unit tests, or
the generated project to run the UI tests.

What is covered:

| Target | Tests |
|---|---|
| `CoreTests` | every shared vector of `api/test-vectors` (phone, display name), phone normalisation, display name and code validation, `AppError` retry values, stored session format (including the pre-expiry format), progress expiry, `Deadline`, coordinate rounding, city list |
| `NetworkingTests` | contract tests decoding every onboarding fixture, request bodies, `problem+json` mapping with `Retry-After` and field errors, session ownership (refresh rejected with 400/401/403 clears the session, 503/429/unreadable/2xx-without-tokens/offline keep it, second 401 clears it, logout during an in-flight refresh stays logged out, logout never refreshes, proactive refresh under 60 s), `Idempotency-Key` and `Accept-Language`, transport error mapping, SPKI pins for RSA 2048/3072/4096 and EC P-256/P-384 |
| `SecureStorageTests` | keychain round trip of the session (skipped when the test process has no keychain access) |
| `PersistenceTests` | onboarding progress store on an in-memory container |
| `DesignSystemTests` | palette, type scale and spacing match `design/tokens.json`; Manrope registration |
| `FakeAPITests` | the demo-mode rules |
| `OnboardingFeatureTests` | view models of every step and the coordinator, start-up routing (`StartupRouter`: resume on Phone, 24 h expiry, `GET /me` reconciliation and its time limit), error message mapping, with a fake repository |
| `HomeFeatureTests` | home view model |
| `ProfitNetUITests` | onboarding happy path, wrong code, invalid phone (demo API) |

## Conventions

- View models are `@Observable` classes on `@MainActor` with an immutable-style
  state `struct`; views never talk to repositories directly.
- Navigation uses `NavigationStack` with the typed `OnboardingRoute` enum.
- All user-facing text comes from `ProfitNet/Resources/Localizable.xcstrings`
  (Romanian source, English translation) through `L10nKey` / `L10n` in
  `DesignSystem`. The keys are the cross-platform keys from the specification.
  Because the catalog lives in the app target, package unit tests see the keys,
  not the texts; view models therefore expose keys.
- Errors are `AppError(code, status, retryAfterSeconds, fieldErrors)`; the
  message is chosen by `ErrorMessages` from `code` and `status`
  (docs/06 §7.8), the server's `detail` is never shown.
- The session has one owner, the `SessionManager` actor (`APIClient.sessionManager`):
  sign-in, logout, refresh and launch-time clearing go through it. It keeps a
  generation counter so a refresh that is in flight during logout cannot store
  tokens again, refreshes proactively when the token expires within 60 s, and
  ends the session only when `/auth/refresh` answers 400, 401 or 403 or a
  repeated request still gets 401. The token pair and its expiry are one
  keychain item.
- `POST`, `PUT` and `PATCH` carry an `Idempotency-Key` (one UUID per logical
  call, reused for the repeat after a 401); every request carries
  `Accept-Language` (`ro` or `en`).
- Diagnostics: `AppLogger` (on `os.Logger`) logs event names, paths, statuses
  and error types only, never phone numbers, codes, tokens, names or bodies.
  Error-level entries go to the `CrashReporter` passed to
  `AppDependencies.live(crashReporter:)` (no-op by default).
- Colours and type sizes are defined once in `DesignSystem` and verified against
  `design/tokens.json` by a unit test. Fonts scale with Dynamic Type.
- Certificate pinning: `PinningDelegate` hashes each certificate's
  SubjectPublicKeyInfo (RSA 2048/3072/4096, EC P-256/P-384) and compares it with
  the `API_PINS` build setting. Debug builds have no pins (pinning off); see
  "Build configuration" for the release rule.
