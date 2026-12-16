import Core
import Foundation

/// Maps an `application/problem+json` body (RFC 9457) to `AppError`.
public enum ProblemDecoder {
    private struct Problem: Decodable {
        let code: String?
        let retryAfterSeconds: Int?
        let errors: [String: [String]]?

        private enum CodingKeys: String, CodingKey {
            case code
            case retryAfterSeconds
            case errors
        }

        // Every member is read leniently: a malformed optional member must
        // not hide the `code`.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.code = try? container.decodeIfPresent(String.self, forKey: .code)
            self.retryAfterSeconds = try? container.decodeIfPresent(Int.self, forKey: .retryAfterSeconds)
            self.errors = try? container.decodeIfPresent([String: [String]].self, forKey: .errors)
        }
    }

    /// Maps a non-2xx response, reading `Retry-After` from its headers.
    public static func error(from data: Data, response: HTTPURLResponse) -> AppError {
        error(
            from: data,
            status: response.statusCode,
            retryAfterHeader: response.value(forHTTPHeaderField: "Retry-After")
        )
    }

    /// - Parameters:
    ///   - data: The response body. May be empty or not JSON at all.
    ///   - status: The HTTP status code of the response.
    ///   - retryAfterHeader: The value of the `Retry-After` header, if any.
    public static func error(from data: Data, status: Int, retryAfterHeader: String? = nil) -> AppError {
        let problem = try? JSONDecoder().decode(Problem.self, from: data)

        var code = fallbackCode(for: status)
        if let problemCode = problem?.code, !problemCode.isEmpty {
            code = problemCode
        }

        // The retry time: header first, then the body, then the shared
        // default. Only rate-limited responses carry one.
        var retryAfterSeconds: Int?
        if status == 429 || code == AppError.Code.rateLimited {
            if let fromHeader = parseRetryAfter(retryAfterHeader) {
                retryAfterSeconds = fromHeader
            } else if let fromBody = problem?.retryAfterSeconds, fromBody >= 0 {
                retryAfterSeconds = fromBody
            } else {
                retryAfterSeconds = AppError.defaultRetryAfterSeconds
            }
        }

        return AppError(
            code: code,
            status: status,
            retryAfterSeconds: retryAfterSeconds,
            fieldErrors: problem?.errors ?? [:]
        )
    }

    /// Parses a `Retry-After` header given in whole seconds. The HTTP-date
    /// form is not used by the API and yields `nil`.
    public static func parseRetryAfter(_ header: String?) -> Int? {
        guard let header else {
            return nil
        }
        let trimmed = header.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              trimmed.unicodeScalars.allSatisfy({ $0.value >= 48 && $0.value <= 57 }),
              let seconds = Int(trimmed)
        else {
            return nil
        }
        return seconds
    }

    private static func fallbackCode(for status: Int) -> String {
        switch status {
        case 401:
            return AppError.Code.unauthorized
        case 429:
            return AppError.Code.rateLimited
        default:
            return AppError.Code.unknown
        }
    }
}
