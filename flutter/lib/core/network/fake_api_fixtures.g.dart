// GENERATED FILE - DO NOT EDIT.
// Source: api/fixtures/*.json
// Regenerate with: dart run tool/sync_shared_assets.dart
//
// Imported only by the fake API, which release builds never
// construct, so this map is tree-shaken out of them (F-5).

/// The shared reference responses, by file name.
const Map<String, String> fakeApiFixtures = <String, String>{
  'auth_otp_request.202.json': r'''
{ "challengeId": "0193f6a0-1c2d-7b3a-9e4f-5a6b7c8d9e01", "retryAfterSeconds": 30 }
''',
  'auth_otp_verify.200.json': r'''
{
  "accessToken": "fixture.access.token",
  "refreshToken": "fixture-refresh-token-1",
  "expiresInSeconds": 900,
  "user": {
    "id": "0193f6a0-2a00-7000-8000-000000000001",
    "displayName": "",
    "avatarUrl": null,
    "city": null,
    "verificationTier": "PHONE",
    "sellerType": "OCCASIONAL",
    "badges": [],
    "completedTransactions": 0,
    "memberSince": "2026-11-23",
    "traderInfo": null,
    "phone": "+40712345678",
    "email": null,
    "emailVerified": false,
    "locale": "ro",
    "currency": "RON",
    "homeLocation": null,
    "limits": {
      "maxTransaction": {
        "amountMinor": 150000,
        "currency": "RON"
      },
      "monthlyVolume": {
        "amountMinor": 500000,
        "currency": "RON"
      }
    },
    "onboardingCompleted": false
  },
  "isNewUser": true
}''',
  'auth_refresh.200.json': r'''
{
  "accessToken": "fixture.access.token.2",
  "refreshToken": "fixture-refresh-token-2",
  "expiresInSeconds": 900
}''',
  'categories.200.json': r'''
[
  {
    "id": "0193f6a0-3c00-7000-8000-000000000001",
    "parentId": null,
    "slug": "haine",
    "name": "Haine și încălțăminte",
    "iconKey": "clothing",
    "isVehicle": false
  },
  {
    "id": "0193f6a0-3c00-7000-8000-000000000002",
    "parentId": null,
    "slug": "electronice",
    "name": "Electronice",
    "iconKey": "electronics",
    "isVehicle": false
  },
  {
    "id": "0193f6a0-3c00-7000-8000-000000000003",
    "parentId": null,
    "slug": "mobila",
    "name": "Mobilă",
    "iconKey": "furniture",
    "isVehicle": false
  },
  {
    "id": "0193f6a0-3c00-7000-8000-000000000004",
    "parentId": null,
    "slug": "carti",
    "name": "Cărți",
    "iconKey": "books",
    "isVehicle": false
  },
  {
    "id": "0193f6a0-3c00-7000-8000-000000000005",
    "parentId": null,
    "slug": "jucarii",
    "name": "Jucării și copii",
    "iconKey": "toys",
    "isVehicle": false
  },
  {
    "id": "0193f6a0-3c00-7000-8000-000000000006",
    "parentId": null,
    "slug": "sport",
    "name": "Sport și timp liber",
    "iconKey": "sport",
    "isVehicle": false
  },
  {
    "id": "0193f6a0-3c00-7000-8000-000000000007",
    "parentId": null,
    "slug": "casa",
    "name": "Casă și grădină",
    "iconKey": "home",
    "isVehicle": false
  },
  {
    "id": "0193f6a0-3c00-7000-8000-000000000008",
    "parentId": null,
    "slug": "auto",
    "name": "Auto și piese",
    "iconKey": "vehicle",
    "isVehicle": true
  }
]''',
  'me.new.200.json': r'''
{
  "id": "0193f6a0-2a00-7000-8000-000000000001",
  "displayName": "",
  "avatarUrl": null,
  "city": null,
  "verificationTier": "PHONE",
  "sellerType": "OCCASIONAL",
  "badges": [],
  "completedTransactions": 0,
  "memberSince": "2026-11-23",
  "traderInfo": null,
  "phone": "+40712345678",
  "email": null,
  "emailVerified": false,
  "locale": "ro",
  "currency": "RON",
  "homeLocation": null,
  "limits": {
    "maxTransaction": { "amountMinor": 150000, "currency": "RON" },
    "monthlyVolume": { "amountMinor": 500000, "currency": "RON" }
  },
  "onboardingCompleted": false
}
''',
  'me.onboarded.200.json': r'''
{
  "id": "0193f6a0-2a00-7000-8000-000000000001",
  "displayName": "Ioana",
  "avatarUrl": null,
  "city": "Cluj-Napoca",
  "verificationTier": "PHONE",
  "sellerType": "OCCASIONAL",
  "badges": [
    { "attribute": "PUNCTUAL", "confirmations": 23 },
    { "attribute": "AS_DESCRIBED", "confirmations": 31 }
  ],
  "completedTransactions": 34,
  "memberSince": "2026-11-23",
  "traderInfo": null,
  "phone": "+40712345678",
  "email": null,
  "emailVerified": false,
  "locale": "ro",
  "currency": "RON",
  "homeLocation": { "lat": 46.77, "lng": 23.6 },
  "limits": {
    "maxTransaction": { "amountMinor": 150000, "currency": "RON" },
    "monthlyVolume": { "amountMinor": 500000, "currency": "RON" }
  },
  "onboardingCompleted": true
}
''',
  'me_consents.200.json': r'''
[
  {
    "purpose": "TERMS",
    "granted": true,
    "policyVersion": "2026-11",
    "updatedAt": "2026-11-23T10:00:00Z"
  },
  {
    "purpose": "PRIVACY",
    "granted": true,
    "policyVersion": "2026-11",
    "updatedAt": "2026-11-23T10:00:00Z"
  },
  {
    "purpose": "MARKETING",
    "granted": false,
    "policyVersion": "2026-11",
    "updatedAt": "2026-11-23T10:00:00Z"
  },
  {
    "purpose": "ANALYTICS",
    "granted": false,
    "policyVersion": "2026-11",
    "updatedAt": "2026-11-23T10:00:00Z"
  },
  {
    "purpose": "LOCATION",
    "granted": true,
    "policyVersion": "2026-11",
    "updatedAt": "2026-11-23T10:00:00Z"
  },
  {
    "purpose": "AI_PHOTO_PROCESSING",
    "granted": false,
    "policyVersion": "2026-11",
    "updatedAt": "2026-11-23T10:00:00Z"
  }
]''',
  'problem_otp_invalid.422.json': r'''
{
  "type": "https://api.profitnet.example/problems/otp-invalid",
  "title": "Cod incorect",
  "status": 422,
  "detail": "Codul introdus nu este corect sau a expirat.",
  "code": "OTP_INVALID"
}''',
  'problem_rate_limited.429.json': r'''
{
  "type": "https://api.profitnet.example/problems/rate-limited",
  "title": "Prea multe încercări",
  "status": 429,
  "detail": "Încearcă din nou peste câteva minute.",
  "code": "RATE_LIMITED",
  "retryAfterSeconds": 60
}
''',
};
