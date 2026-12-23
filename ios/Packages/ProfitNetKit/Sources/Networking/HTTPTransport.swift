import Core
import Foundation

/// Builds and performs requests. Knows nothing about token refresh.
struct HTTPTransport: Sendable {
    let baseURL: URL
    let session: URLSession
    let logger: AppLogger

    /// - Parameter idempotencyKey: Sent as `Idempotency-Key`. The caller
    ///   passes the same key when it repeats the same logical call.
    func perform(
        _ endpoint: Endpoint,
        accessToken: String?,
        idempotencyKey: String? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        let request = try makeRequest(endpoint, accessToken: accessToken, idempotencyKey: idempotencyKey)
        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw AppError.unknown
            }
            return (data, httpResponse)
        } catch let error as AppError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            throw mapped(error, path: endpoint.path)
        } catch {
            // Any other failure of the URL loading system means the request
            // did not complete; the UI shows the connection message.
            logger.error(.network, "request_failed", operation: endpoint.path, error: error)
            throw AppError.network
        }
    }

    private func mapped(_ error: URLError, path: String) -> Error {
        switch error.code {
        case .cancelled:
            // Only a cancelled Swift task is a cancellation. URLSession also
            // reports `.cancelled` when the authentication challenge was
            // rejected (a certificate pin mismatch); that must surface as an
            // error instead of being ignored silently.
            if Task.isCancelled {
                return CancellationError()
            }
            logger.error(.network, "request_cancelled_by_session", operation: path, error: error)
            return AppError.untrustedServer
        case .serverCertificateUntrusted,
             .serverCertificateHasBadDate,
             .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid,
             .clientCertificateRejected,
             .clientCertificateRequired:
            logger.error(.network, "server_trust_failed", operation: path, error: error)
            return AppError.untrustedServer
        case .timedOut:
            logger.info(.network, "request_timed_out", operation: path)
            return AppError.timeout
        default:
            logger.info(.network, "request_failed_transport", operation: path, status: error.code.rawValue)
            return AppError.network
        }
    }

    func makeRequest(
        _ endpoint: Endpoint,
        accessToken: String?,
        idempotencyKey: String? = nil
    ) throws -> URLRequest {
        var base = baseURL.absoluteString
        while base.hasSuffix("/") {
            base.removeLast()
        }
        let path = endpoint.path.hasPrefix("/") ? endpoint.path : "/" + endpoint.path
        guard let url = URL(string: base + path) else {
            throw AppError.unknown
        }

        var request = URLRequest(url: url)
        request.httpMethod = endpoint.method.rawValue
        request.setValue("application/json, application/problem+json", forHTTPHeaderField: "Accept")
        request.setValue(Self.acceptLanguage, forHTTPHeaderField: "Accept-Language")
        if let body = endpoint.body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let accessToken {
            request.setValue("Bearer " + accessToken, forHTTPHeaderField: "Authorization")
        }
        if let idempotencyKey {
            request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }
        return request
    }

    /// The app's language: `en` when the app runs in English, otherwise `ro`.
    /// `preferredLocalizations` is the localization the bundle actually uses,
    /// chosen by the system from the app's supported languages.
    static var acceptLanguage: String {
        let preferred = Bundle.main.preferredLocalizations.first ?? "ro"
        return preferred.hasPrefix("en") ? "en" : "ro"
    }
}
