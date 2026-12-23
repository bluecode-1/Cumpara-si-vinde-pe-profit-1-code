import Core
import Networking
import XCTest

final class PinningDelegateTests: XCTestCase {
    // Public keys generated with OpenSSL for these tests. `raw` is the key as
    // `SecKeyCopyExternalRepresentation` returns it (the content of the SPKI
    // BIT STRING); `pin` is `sha256/` + Base64(SHA-256(DER SPKI)) computed
    // with `openssl pkey -pubout -outform der | openssl dgst -sha256`.
    private let ecP256Raw: String = [
        "BPl4twdpyrK2exVoZ1a1sJJ7+aeUuwIStpnS01VUke1oSPy3QhTbsSkVYLumNRJAWrDlxiqLbNi+",
        "/YuJjom1uso=",
    ].joined()
    private let ecP256Pin: String = "sha256/zwtQKL6Vwm70g6m08tUf+tEMPunxe4ROhH6jN8JV+Hw="

    private let ecP384Raw: String = [
        "BPof2iSC0NSDU05xIodz9xkZL3F5sPYbC2SgcPGsSov1h2JIOPOvExxLxi+zEuZrtvlq2GBfuuoA",
        "E+frUwToNGJLLbFzeL18js9q0AWsUoay5AzEpHcetqrlFqmRthYp1g==",
    ].joined()
    private let ecP384Pin: String = "sha256/l5/d/ZZHX9ZlSjTi/LhMb/Zcx++YcwDXbFpbXQKT+rM="

    private let rsa2048Raw: String = [
        "MIIBCgKCAQEAruNaew9FYOVZsyg1YMgrPEVXvg8/hPWDxgbuOPIxOoZADv/gPAoZzYE/WbD0nuxy",
        "lblfpHo7ejI4tXmiqHn3RBGYWBgRchIHc5GtG6nSuD363HZJbp9S8rqnuwf4VdH4DF5FicKbP7v4",
        "WJiZmKMkOJz1JVdhA0DjVC1YQ6awFTV7egdHRPKa/1aUQHRV1F/6tCZGaXNgo9wVsdiJpQdIEhUI",
        "vMh+/BHTOX4ZugAAyTSc28JPGetbzH6Z7U/XSY3W+W7UdP0v0RcrzmM3Xz3o0bPk3pfeXoshUlv4",
        "pGtYUvBa3MGMPk6mXeid67GiY6vVDQmotbMxa/eKRCeGGvH0MQIDAQAB",
    ].joined()
    private let rsa2048Pin: String = "sha256/k+1BdAmlsyl+wHy0xE912Yn8Z3SaF7e8AofKxut85Uc="

    private let rsa3072Raw: String = [
        "MIIBigKCAYEAzZR9/h/6hVlaXP2mFQXpFCvHy00E3nz9DsKPmZNfxg8LvHcbIt5G4EUFPJB5AoMF",
        "IvJ4mKrxPGLZ/nstI+fI3YKqc7ZwjtRCD7Wx6NwaNbyOMpcPDi2T9oGqUzEgAs5Q/kXSXRHnvW3h",
        "XttBEEt/aAcm3J3D/raqv+s0iNraAwX8mSTwy4bAniIEB2kiDzpILEkZK2eX7cZRludjOV17z9A2",
        "EEIJA2g3ytShCc6pIRvih/+p5QTLAMQXO+0NKWsZkHEPh7Mm/lJWUtdNrtumhqR2TwotjIDid1ur",
        "vzEsgRNwmR6GMeG/dx1nqoY1amAs2zRkLkkav3/k9ttbvoyxr5oHBSVmFm9QRBjxUZRsyD/N2VjD",
        "fJ65MhP8fHvyT8T/V//VCCbePt8jod2GrQJHjf4iB8uMo/mL28p7NmqYpmS5OflOcUPKu0wqkytI",
        "sKqkrKzRAzOKRuXub09WeE5cKUryoMs+leQjU1nBuXGYGbVb++apj7v2yibP6EYr7aRjAgMBAAE=",
    ].joined()
    private let rsa3072Pin: String = "sha256/vKE3/pC1OsrrW+MoUL+9ISIQlrtOLik66ipHkxLyRME="

    private let rsa4096Raw: String = [
        "MIICCgKCAgEAtLtOVjPXznFCFPvmvvTg0o14oF3YCmPaxXXm0NjPp7mgRUFkBNgWQMoc6GXL2yvV",
        "O9CS7qEY/KuacdqdqjNXivbARMxfvBZ3bS+5emwi5R9xyiqTWbgH/lnK79Nd5dsUXhyVdYXXrcn5",
        "lwFrQdAzBs9qQifVYGuXlwMoo6gBW5oxTCErivUA9v+xzTIBzyLB96Pede4NF54IpwHcEyIaXiEx",
        "A2Xzu+7zH8RSJKDrXZC4iHsqnrhv+R7jOrdEBpUHc21q2rkCnskbRZa1ubQlQnIx5kvlYtoyjRhp",
        "ujCDT6HLrvuguIYNd88MRmXulVMLhVRD0USxW+oDAJ1gG3qMq+Iu7rweLtzzef55cjXreTq85RUp",
        "vXg/s+DJZtil4R8BVa56FfYXGZhPkrus6YBxPCG6Md4FkPS6Id41B1UZ01WJm0+Q54HENVamhK7A",
        "xiAIze3Pzy24rIhTiGXMse0N2KtX1ET8ZABwFI8m7AFcsOjdJBgO2lTujaWIXxdSVCfJjgFydIQE",
        "QMtQIlK6PXdh4WUaXuQIOtyHt1I4AzW1IGVTf31J6K9j8nFS/a2ilWDBWsHgu0dJmJgrbHyKCxBq",
        "EXZnOVifYr5a7yHDPBz3J72sKWfGr9/cvkTh1U8pe2riuxn94JW4mNs8dPER3c3E5DH6WMPN27oY",
        "OBtnFreZ5nMCAwEAAQ==",
    ].joined()
    private let rsa4096Pin: String = "sha256/Y9pM1kScDHEA2K10SYgQvG5QBdg0gbChsQIoV0uNGQw="

    private func data(_ base64: String) throws -> Data {
        try XCTUnwrap(Data(base64Encoded: base64))
    }

    func testEmptyPinSetDisablesPinning() {
        XCTAssertFalse(PinningDelegate().isEnabled)
        XCTAssertTrue(PinningDelegate(pins: [ecP256Pin]).isEnabled)
    }

    func testPinsInAnotherFormAreIgnored() {
        // A bare Base64 hash (the old iOS format) is not a valid pin.
        XCTAssertFalse(PinningDelegate(pins: ["47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU="]).isEnabled)
    }

    func testECP256PinIsTheHashOfTheSPKI() throws {
        XCTAssertEqual(
            PinningDelegate.pin(algorithm: .ellipticCurve, keySizeInBits: 256, publicKeyData: try data(ecP256Raw)),
            ecP256Pin
        )
    }

    func testECP384PinIsTheHashOfTheSPKI() throws {
        XCTAssertEqual(
            PinningDelegate.pin(algorithm: .ellipticCurve, keySizeInBits: 384, publicKeyData: try data(ecP384Raw)),
            ecP384Pin
        )
    }

    func testRSAPinsAreTheHashOfTheSPKI() throws {
        XCTAssertEqual(
            PinningDelegate.pin(algorithm: .rsa, keySizeInBits: 2048, publicKeyData: try data(rsa2048Raw)),
            rsa2048Pin
        )
        XCTAssertEqual(
            PinningDelegate.pin(algorithm: .rsa, keySizeInBits: 3072, publicKeyData: try data(rsa3072Raw)),
            rsa3072Pin
        )
        XCTAssertEqual(
            PinningDelegate.pin(algorithm: .rsa, keySizeInBits: 4096, publicKeyData: try data(rsa4096Raw)),
            rsa4096Pin
        )
    }

    func testUnsupportedKeysHaveNoPin() throws {
        // Unknown sizes.
        XCTAssertNil(PinningDelegate.pin(algorithm: .rsa, keySizeInBits: 1024, publicKeyData: try data(rsa2048Raw)))
        XCTAssertNil(PinningDelegate.pin(algorithm: .ellipticCurve, keySizeInBits: 521, publicKeyData: try data(ecP256Raw)))
        // Data whose length does not match the declared type.
        XCTAssertNil(PinningDelegate.pin(algorithm: .ellipticCurve, keySizeInBits: 384, publicKeyData: try data(ecP256Raw)))
        XCTAssertNil(PinningDelegate.pin(algorithm: .rsa, keySizeInBits: 2048, publicKeyData: Data()))
    }
}
