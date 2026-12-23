# ProfitNet

Aplicație C2C de vânzare, cumpărare și schimb de obiecte second-hand (România), în trei variante native — Android (Java), Flutter și iOS (SwiftUI) — peste un backend comun ASP.NET Core.

## Livrabile

| Pas | Conținut | Stare |
|---|---|---|
| 1 | [Analiza diferențierii](docs/01-analiza-diferentiere.md) | Confirmat |
| 2 | [Arhitectura de sistem](docs/02-arhitectura-sistem.md), [modelul de date](docs/03-model-date.md), [specificația OpenAPI 3.1](api/openapi.yaml) | Confirmat |
| 3 | [Structura de proiect pe platforme](docs/04-structura-proiect.md), [direcții de design](docs/05-directii-design.md) | Confirmat |
| 4a | Fundația și [onboardingul](docs/06-flux-onboarding.md) pe [Android](android/), [Flutter](flutter/) și [iOS](ios/) | În așteptarea confirmării |
| 4b–4e | Publicare cu fotografiere ghidată, căutare și hartă, chat cu ofertă, escrow cu QR | — |
| 5 | Plan MVP de 12 săptămâni și foaie de parcurs | — |
| 6 | Riscuri și atenuări | — |

## Starea codului

- **Backend-ul nu există încă în acest depozit.** Cele trei aplicații rulează, în build-urile de dezvoltare, peste un API simulat care răspunde cu fișierele din [`api/fixtures/`](api/fixtures/). Contractul este [`api/openapi.yaml`](api/openapi.yaml).
- Lista de îmbunătățiri rezultată din analiza codului este în [`docs/IMPROVEMENTS.md`](docs/IMPROVEMENTS.md).
- Aplicația iOS nu a fost încă compilată; primul build are loc în CI (`.github/workflows/ios.yml`).

## Cum rulezi

| Platformă | Cerințe | Comenzi (din directorul platformei) |
|---|---|---|
| [Android](android/) | JDK 17 sau mai nou (JDK 21 pentru testele Robolectric), Android SDK 36 | `./gradlew installDebug` · verificări: `./gradlew lintDebug test` |
| [Flutter](flutter/README.md) | Flutter 3.50.1 | `flutter pub get` · `flutter run --dart-define=FAKE_API=true` · verificări: `flutter analyze && flutter test` |
| [iOS](ios/README.md) | Xcode 16, XcodeGen | `xcodegen generate` · se deschide `ProfitNet.xcodeproj` |

Build-urile de lansare cer adresa reală a API-ului și cel puțin două pinuri de certificat; fără ele eșuează intenționat (vezi [`docs/06-flux-onboarding.md`](docs/06-flux-onboarding.md), secțiunea 7.9).

## Fișiere comune

Sursa unică pentru fixture-uri, vectori de test, fonturi și culori este în `api/` și `design/`. După ce le modifici:

```sh
tools/sync-shared.sh          # copiază în fiecare aplicație
tools/sync-shared.sh --check  # verifică doar (rulează și în CI)
python3 tools/check_contract.py  # validează contractul și fixture-urile (pyyaml, jsonschema)
```

## CI

Fluxurile din `.github/workflows/` rulează la fiecare pull request: `contract` (OpenAPI, fixture-uri, fișiere comune), `android`, `flutter` și `ios`.
