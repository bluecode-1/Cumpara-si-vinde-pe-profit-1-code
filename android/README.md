# ProfitNet for Android

Native Android app (Java, XML views with ViewBinding, MVVM, Hilt, Room, Retrofit/OkHttp,
Navigation). This step contains the foundation (networking, session, storage, theme) and the
onboarding flow described in [`docs/06-flux-onboarding.md`](../docs/06-flux-onboarding.md).

## Layout

```
android/
├── app/                    # single activity, start-destination rules, Hilt root, diagnostics
├── core/
│   ├── common/             # plain Java: AppError, Result, AppExecutors, BackgroundTasks, validators, AppLogger
│   ├── model/              # plain Java domain models
│   ├── network/            # Retrofit APIs, DTOs, ApiCaller, auth interceptor and token refresh, pinning
│   │   └── src/debug/      # the fake API (demo mode); never compiled into release builds
│   ├── security/           # KeystoreTokenStore, SessionManager
│   ├── database/           # Room database (onboarding progress); schemas/ holds the exported schemas
│   ├── designsystem/       # Livadă theme, colours, Manrope, shared styles and error texts
│   └── navigation/         # SafeNavigation: navigation that tolerates double taps and late events
├── feature/
│   ├── onboarding/         # domain/ data/ ui/ for the seven onboarding steps
│   └── home/               # provisional home screen (greeting + sign out)
├── build-logic/            # convention plugins (profitnet.*) and the build settings (BuildSettings)
└── gradle/
    ├── libs.versions.toml  # every dependency version
    └── verification-metadata.xml  # SHA-256 of every dependency (Gradle dependency verification)
```

The shared sources of truth stay outside `android/` and are read in place or copied at build
time, never edited here: `api/fixtures` (fake API and tests), `api/test-vectors` (validation
rules) and `design/` (colour tokens and fonts, checked by `DesignTokenParityTest`).

## Requirements

- JDK 21 or newer (the Robolectric unit tests run on the SDK 36 framework, which needs 21).
- Android SDK with `platforms;android-36` and `build-tools;35.0.0`; point `sdk.dir` in
  `local.properties` (or `ANDROID_HOME`) at it.

## Build, run and test

Run from `android/`:

| What | Command |
|---|---|
| Install the debug app (demo mode) | `./gradlew installDebug` |
| Unit tests (JVM and Robolectric) | `./gradlew test` |
| Lint | `./gradlew lintDebug` |
| Instrumented tests (device or emulator) | `./gradlew connectedDebugAndroidTest` |
| Release APK (needs the release configuration below) | `./gradlew :app:assembleRelease` |

CI (`.github/workflows/android.yml`) runs `lintDebug test`, `assembleDebugAndroidTest`, a
release build with `-Pprofitnet.allowUnpinnedRelease=true`, a check that the release build
without it is refused, and the instrumented tests on an emulator.

## Configuration

Everything is set with Gradle properties, on the command line (`-Pname=value`) or in
`~/.gradle/gradle.properties`. They are validated when the build is configured.

| Property | Default | Meaning |
|---|---|---|
| `profitnet.apiBaseUrl` | `https://api.profitnet.example/v1/` (placeholder) | https URL of the API, ending in `/` |
| `profitnet.certificatePins` | none | comma-separated SPKI pins, `sha256/<base64>`; a release needs a primary and a backup |
| `profitnet.fakeApi` | `true` | debug builds only: `true` answers every request with the fake API; `false` talks to `profitnet.apiBaseUrl` |
| `profitnet.allowUnpinnedRelease` | `false` | `true` skips the release check; for CI compile verification only, never for a build that ships |
| `profitnet.termsUrl`, `profitnet.privacyUrl` | placeholders | the legal documents linked from the consents screen |
| `profitnet.policyVersion` | `2026-11` | policy version sent with every consent |

### Demo mode and a real backend

Debug builds run in **demo mode** by default: `core/network/src/debug` installs an OkHttp
interceptor that answers every request from `api/fixtures` (code `123456` signs in). To try a
debug build against a real server, for example staging:

```sh
./gradlew installDebug -Pprofitnet.fakeApi=false \
    -Pprofitnet.apiBaseUrl=https://api.staging.profitnet.example/v1/
```

Pins are optional in debug builds; if given they are enforced. The fake is never part of a
release build, whatever the properties say. The instrumented happy-path test expects demo mode.

### Release builds

`:app:verifyReleaseConfig` refuses a release APK or bundle with the placeholder API host or
with fewer than two certificate pins, before anything is compiled:

```sh
./gradlew :app:assembleRelease \
    -Pprofitnet.apiBaseUrl=https://api.<real host>/v1/ \
    -Pprofitnet.certificatePins=sha256/<primary>,sha256/<backup>
```

No signing configuration is committed; the release keystore is provided by the delivery
pipeline. See `docs/06-flux-onboarding.md`, section 7.9.

## Dependencies

- Versions live in `gradle/libs.versions.toml`; Dependabot proposes updates. Lint reports
  outdated dependencies, plugin and target SDK as warnings (`NewerVersionAvailable` is off
  because it needs the network while lint runs).
- The Gradle distribution is pinned by `distributionSha256Sum` in
  `gradle/wrapper/gradle-wrapper.properties`.
- Gradle dependency verification checks the SHA-256 of every downloaded artifact against
  `gradle/verification-metadata.xml`. After adding or updating a dependency, regenerate it over
  the tasks CI runs and review the diff:

  ```sh
  ./gradlew --write-verification-metadata sha256 \
      lintDebug test assembleDebugAndroidTest \
      :app:assembleRelease -Pprofitnet.allowUnpinnedRelease=true
  ```

  `-sources.jar` and `-javadoc.jar` files (downloaded by the IDE) are trusted without a
  checksum. A build that fails with "Dependency verification failed" downloaded an artifact
  that is not listed or does not match: never edit the checksum to make it pass without
  finding out why.

  If the wrapper's `distributionUrl` changes, update `distributionSha256Sum` from
  `https://services.gradle.org/distributions/<file>.sha256`.
