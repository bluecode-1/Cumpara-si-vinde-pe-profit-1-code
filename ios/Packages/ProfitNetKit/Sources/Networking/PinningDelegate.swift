import CryptoKit
import Foundation
import Security

/// `URLSessionDelegate` that performs public-key pinning.
///
/// A pin has the form `sha256/<base64>`, where the Base64 part is the SHA-256
/// digest of the certificate's DER-encoded SubjectPublicKeyInfo (SPKI). This
/// is the format OkHttp's `CertificatePinner` uses, so one pin list works on
/// Android, Flutter and iOS (docs/06-flux-onboarding.md §7.9). A pin can be
/// produced with:
///
///     openssl x509 -in cert.pem -pubkey -noout \
///       | openssl pkey -pubin -outform der \
///       | openssl dgst -sha256 -binary | openssl enc -base64
///
/// With an empty pin set, pinning is disabled and the system's default trust
/// evaluation applies. That is what debug builds use with the demo API.
public final class PinningDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    /// The public-key algorithms a pin can be computed for.
    public enum KeyAlgorithm: Sendable {
        case rsa
        case ellipticCurve
    }

    public static let pinPrefix = "sha256/"

    private let pins: Set<String>

    /// - Parameter pins: Pins in the `sha256/<base64>` form. Entries in any
    ///   other form are ignored.
    public init(pins: Set<String> = []) {
        self.pins = pins.filter { $0.hasPrefix(PinningDelegate.pinPrefix) }
        super.init()
    }

    public var isEnabled: Bool {
        !pins.isEmpty
    }

    public func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard isEnabled,
              challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust
        else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        // The chain must be valid for the system first; pinning is an
        // additional check, not a replacement.
        var evaluationError: CFError?
        guard SecTrustEvaluateWithError(trust, &evaluationError) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }

        let certificates = (SecTrustCopyCertificateChain(trust) as? [SecCertificate]) ?? []
        for certificate in certificates {
            if let pin = Self.pin(for: certificate), pins.contains(pin) {
                completionHandler(.useCredential, URLCredential(trust: trust))
                return
            }
        }
        // No certificate of the chain matches a pin. URLSession reports this
        // as `URLError.cancelled`; `HTTPTransport` turns it into an error.
        completionHandler(.cancelAuthenticationChallenge, nil)
    }

    /// The pin of a certificate's public key, or `nil` if the key cannot be
    /// read or its type is not supported.
    public static func pin(for certificate: SecCertificate) -> String? {
        guard let key = SecCertificateCopyKey(certificate),
              let keyData = SecKeyCopyExternalRepresentation(key, nil) as Data?,
              let attributes = SecKeyCopyAttributes(key) as? [String: Any],
              let keyType = attributes[kSecAttrKeyType as String] as? String,
              let keySizeInBits = attributes[kSecAttrKeySizeInBits as String] as? Int
        else {
            return nil
        }

        let algorithm: KeyAlgorithm
        if keyType == (kSecAttrKeyTypeRSA as String) {
            algorithm = .rsa
        } else if keyType == (kSecAttrKeyTypeECSECPrimeRandom as String) {
            algorithm = .ellipticCurve
        } else {
            return nil
        }
        return pin(algorithm: algorithm, keySizeInBits: keySizeInBits, publicKeyData: keyData)
    }

    /// The `sha256/<base64>` pin of a public key.
    ///
    /// - Parameters:
    ///   - algorithm: RSA or elliptic curve.
    ///   - keySizeInBits: 2048, 3072 or 4096 for RSA; 256 or 384 for EC.
    ///   - publicKeyData: The key as returned by
    ///     `SecKeyCopyExternalRepresentation`: PKCS#1 `RSAPublicKey` for RSA,
    ///     the uncompressed ANSI X9.63 point (`04 || X || Y`) for EC.
    /// - Returns: `nil` for an unsupported key type or size, or when the
    ///   data does not have the length that type implies.
    public static func pin(algorithm: KeyAlgorithm, keySizeInBits: Int, publicKeyData: Data) -> String? {
        guard let spki = subjectPublicKeyInfo(
            algorithm: algorithm,
            keySizeInBits: keySizeInBits,
            publicKeyData: publicKeyData
        ) else {
            return nil
        }
        return pinPrefix + Data(SHA256.hash(data: spki)).base64EncodedString()
    }

    /// Builds the DER SubjectPublicKeyInfo by prepending the fixed ASN.1
    /// header of the key type to the raw key. `SecKeyCopyExternalRepresentation`
    /// does not include that header, and a pin is defined over the full SPKI.
    static func subjectPublicKeyInfo(
        algorithm: KeyAlgorithm,
        keySizeInBits: Int,
        publicKeyData: Data
    ) -> Data? {
        let header: [UInt8]
        let expectedKeyLength: Int
        switch (algorithm, keySizeInBits) {
        case (.rsa, 2048):
            header = SPKIHeader.rsa2048
            expectedKeyLength = 270
        case (.rsa, 3072):
            header = SPKIHeader.rsa3072
            expectedKeyLength = 398
        case (.rsa, 4096):
            header = SPKIHeader.rsa4096
            expectedKeyLength = 526
        case (.ellipticCurve, 256):
            header = SPKIHeader.ecP256
            expectedKeyLength = 65
        case (.ellipticCurve, 384):
            header = SPKIHeader.ecP384
            expectedKeyLength = 97
        default:
            return nil
        }
        // The headers encode fixed lengths. An RSA key with an unusual public
        // exponent has a different length and cannot be pinned this way.
        guard publicKeyData.count == expectedKeyLength else {
            return nil
        }
        var spki = Data(header)
        spki.append(publicKeyData)
        return spki
    }
}

/// ASN.1 headers of SubjectPublicKeyInfo: everything in front of the raw key
/// bytes (outer SEQUENCE, AlgorithmIdentifier, BIT STRING tag, length and
/// unused-bits byte). The RSA lengths assume the public exponent 65537.
private enum SPKIHeader {
    static let rsa2048: [UInt8] = [
        0x30, 0x82, 0x01, 0x22, 0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86,
        0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00, 0x03, 0x82, 0x01, 0x0f, 0x00,
    ]
    static let rsa3072: [UInt8] = [
        0x30, 0x82, 0x01, 0xa2, 0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86,
        0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00, 0x03, 0x82, 0x01, 0x8f, 0x00,
    ]
    static let rsa4096: [UInt8] = [
        0x30, 0x82, 0x02, 0x22, 0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86,
        0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00, 0x03, 0x82, 0x02, 0x0f, 0x00,
    ]
    static let ecP256: [UInt8] = [
        0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02,
        0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03,
        0x42, 0x00,
    ]
    static let ecP384: [UInt8] = [
        0x30, 0x76, 0x30, 0x10, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02,
        0x01, 0x06, 0x05, 0x2b, 0x81, 0x04, 0x00, 0x22, 0x03, 0x62, 0x00,
    ]
}
