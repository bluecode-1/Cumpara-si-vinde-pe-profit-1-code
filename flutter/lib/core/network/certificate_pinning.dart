import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// Thrown while connecting when the server's key matches no pin.
final class CertificatePinMismatch implements IOException {
  const CertificatePinMismatch(this.host);

  final String host;

  @override
  String toString() => 'CertificatePinMismatch(host: $host)';
}

/// Certificate pinning by public key (spec 7.9), checked in addition to the
/// normal chain validation.
///
/// A pin is `sha256/<base64 of SHA-256 over the DER SubjectPublicKeyInfo>`,
/// the format OkHttp uses, so the same values work on all three platforms.
/// Pinning the key instead of the certificate means a renewed certificate
/// on the same key keeps working.
///
/// **Limitation of `dart:io`:** only the server's own (leaf) certificate is
/// exposed, not the chain. The pins must therefore be the SPKI hashes of
/// the leaf key and of the backup leaf key; an intermediate or root CA pin,
/// which OkHttp and iOS would accept, never matches here.
final class CertificatePinning {
  const CertificatePinning({this.pins = const <String>{}});

  static const CertificatePinning disabled = CertificatePinning();

  static const String pinPrefix = 'sha256/';

  /// Accepted pins. Keep at least two (current + backup) when enabling.
  final Set<String> pins;

  bool get isEnabled => pins.isNotEmpty;

  /// The pin of the certificate with the given DER encoding, or `null` when
  /// it cannot be parsed as X.509.
  static String? pinOf(Uint8List certificateDer) {
    final Uint8List? spki = subjectPublicKeyInfoOf(certificateDer);
    return spki == null
        ? null
        : '$pinPrefix${base64.encode(sha256.convert(spki).bytes)}';
  }

  /// Whether a certificate with the given DER encoding is acceptable.
  bool isTrusted(Uint8List certificateDer) =>
      !isEnabled || pins.contains(pinOf(certificateDer));

  /// Installs the validation on [dio]. A no-op while pinning is disabled.
  ///
  /// The check runs twice. First on the freshly connected TLS socket,
  /// before a single byte of the request is written; this is what keeps the
  /// access token away from an interception proxy with a trusted CA.
  /// Then again on the response (`validateCertificate`), which also covers
  /// the one path the first check cannot see: a tunnel through an HTTP
  /// proxy.
  ///
  /// [securityContext] replaces the platform trust store; for tests.
  void applyTo(Dio dio, {SecurityContext? securityContext}) {
    if (!isEnabled) {
      return;
    }
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () => _createHttpClient(securityContext),
      validateCertificate: (
        X509Certificate? certificate,
        String host,
        int port,
      ) => certificate != null && isTrusted(certificate.der),
    );
  }

  HttpClient _createHttpClient(SecurityContext? securityContext) {
    return HttpClient(context: securityContext)
      ..connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) async {
        if (proxyHost != null && proxyPort != null) {
          // TLS is negotiated later, inside the proxy tunnel.
          return Socket.startConnect(proxyHost, proxyPort);
        }
        if (!uri.isScheme('https')) {
          return Socket.startConnect(uri.host, uri.port);
        }
        final ConnectionTask<SecureSocket> task =
            await SecureSocket.startConnect(
              uri.host,
              uri.port,
              context: securityContext,
            );
        return ConnectionTask.fromSocket<Socket>(
          task.socket.then<Socket>((SecureSocket socket) {
            final X509Certificate? certificate = socket.peerCertificate;
            if (certificate == null || !isTrusted(certificate.der)) {
              socket.destroy();
              throw CertificatePinMismatch(uri.host);
            }
            return socket;
          }),
          task.cancel,
        );
      };
  }
}

/// Extracts the DER-encoded `SubjectPublicKeyInfo` from a DER-encoded X.509
/// certificate, or returns `null` when [certificateDer] is not one.
///
/// ```
/// Certificate    ::= SEQUENCE { tbsCertificate, signatureAlgorithm, signature }
/// TBSCertificate ::= SEQUENCE { [0] version OPTIONAL, serialNumber,
///                               signature, issuer, validity, subject,
///                               subjectPublicKeyInfo, ... }
/// ```
Uint8List? subjectPublicKeyInfoOf(Uint8List certificateDer) {
  const int sequenceTag = 0x30;
  const int explicitVersionTag = 0xA0;

  final _DerElement? certificate = _DerElement.read(certificateDer, 0);
  if (certificate == null || certificate.tag != sequenceTag) {
    return null;
  }
  final _DerElement? tbs = _DerElement.read(
    certificateDer,
    certificate.contentStart,
  );
  if (tbs == null || tbs.tag != sequenceTag || tbs.end > certificate.end) {
    return null;
  }

  int offset = tbs.contentStart;
  _DerElement? next() {
    if (offset >= tbs.end) {
      return null;
    }
    final _DerElement? element = _DerElement.read(certificateDer, offset);
    if (element == null || element.end > tbs.end) {
      return null;
    }
    offset = element.end;
    return element;
  }

  _DerElement? element = next();
  if (element != null && element.tag == explicitVersionTag) {
    element = next(); // serialNumber
  }
  // Skip serialNumber (current), signature, issuer, validity and subject.
  for (int skipped = 0; skipped < 5 && element != null; skipped++) {
    element = next();
  }
  if (element == null || element.tag != sequenceTag) {
    return null;
  }
  return Uint8List.sublistView(certificateDer, element.start, element.end);
}

/// One tag-length-value element of a DER encoding.
final class _DerElement {
  const _DerElement(this.tag, this.start, this.contentStart, this.end);

  /// Reads the element starting at [offset], or returns `null` when the
  /// bytes are truncated or use a form DER does not allow here.
  static _DerElement? read(Uint8List bytes, int offset) {
    if (offset < 0 || offset + 2 > bytes.length) {
      return null;
    }
    final int tag = bytes[offset];
    if (tag & 0x1F == 0x1F) {
      return null; // Multi-byte tags do not occur in a certificate header.
    }
    int cursor = offset + 1;
    final int first = bytes[cursor++];
    int length;
    if (first < 0x80) {
      length = first;
    } else {
      final int count = first & 0x7F;
      if (count == 0 || count > 4 || cursor + count > bytes.length) {
        return null;
      }
      length = 0;
      for (int i = 0; i < count; i++) {
        length = (length << 8) | bytes[cursor++];
      }
    }
    final int end = cursor + length;
    return end > bytes.length ? null : _DerElement(tag, offset, cursor, end);
  }

  final int tag;
  final int start;
  final int contentStart;
  final int end;
}
