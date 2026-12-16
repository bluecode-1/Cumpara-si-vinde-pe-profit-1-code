import Foundation
import os

// Diagnostics (docs/06-flux-onboarding.md §7.10).
//
// What may be logged: the event name, the operation (path or operationId),
// the status and the error type. What is never logged: phone numbers, codes,
// tokens, names, request or response bodies. The logging API below only
// accepts those safe fields, and the event name must be a string literal.

public enum AppLogLevel: String, Sendable {
    case info
    case error
}

public enum AppLogCategory: String, Sendable {
    case app
    case network
    case session
    case storage
    case persistence
}

/// One log line. Contains no user data by construction.
public struct AppLogEntry: Equatable, Sendable {
    public let level: AppLogLevel
    public let category: AppLogCategory
    /// A fixed event name, for example `refresh_rejected`.
    public let event: String
    /// The API path or operation, for example `/auth/refresh`.
    public let operation: String?
    /// HTTP status or `OSStatus`.
    public let status: Int?
    /// The type (and numeric code) of the error, never its description.
    public let errorType: String?

    public init(
        level: AppLogLevel,
        category: AppLogCategory,
        event: String,
        operation: String? = nil,
        status: Int? = nil,
        errorType: String? = nil
    ) {
        self.level = level
        self.category = category
        self.event = event
        self.operation = operation
        self.status = status
        self.errorType = errorType
    }

    /// The line written to the system log.
    public var message: String {
        var parts: [String] = [event]
        if let operation {
            parts.append("op=" + operation)
        }
        if let status {
            parts.append("status=" + String(status))
        }
        if let errorType {
            parts.append("error=" + errorType)
        }
        return parts.joined(separator: " ")
    }
}

/// Hook for a crash / error reporting service. The default does nothing;
/// a real implementation is plugged in at the composition root.
public protocol CrashReporter: Sendable {
    /// Called for every error-level log entry (a non-fatal problem).
    func record(_ entry: AppLogEntry)
}

public struct NoopCrashReporter: CrashReporter {
    public init() {}

    public func record(_ entry: AppLogEntry) {}
}

/// The app's logger. A value type that forwards entries to a sink, so tests
/// can record what was logged.
public struct AppLogger: Sendable {
    private let sink: @Sendable (AppLogEntry) -> Void

    public init(sink: @escaping @Sendable (AppLogEntry) -> Void) {
        self.sink = sink
    }

    /// Discards everything. The default in tests and previews.
    public static let disabled = AppLogger(sink: { _ in })

    /// Writes to the unified system log (`os.Logger`) and forwards
    /// error-level entries to `crashReporter`.
    public static func live(
        subsystem: String,
        crashReporter: CrashReporter = NoopCrashReporter()
    ) -> AppLogger {
        AppLogger(sink: { entry in
            let logger = Logger(subsystem: subsystem, category: entry.category.rawValue)
            let message = entry.message
            switch entry.level {
            case .info:
                // The entry holds no user data (see `AppLogEntry`), so the
                // whole line is public.
                logger.info("\(message, privacy: .public)")
            case .error:
                logger.error("\(message, privacy: .public)")
                crashReporter.record(entry)
            }
        })
    }

    public func info(
        _ category: AppLogCategory,
        _ event: StaticString,
        operation: String? = nil,
        status: Int? = nil
    ) {
        sink(
            AppLogEntry(
                level: .info,
                category: category,
                event: event.description,
                operation: operation,
                status: status
            )
        )
    }

    public func error(
        _ category: AppLogCategory,
        _ event: StaticString,
        operation: String? = nil,
        status: Int? = nil,
        error: Error? = nil
    ) {
        var errorType: String?
        if let error {
            errorType = AppLogger.describe(error)
        }
        sink(
            AppLogEntry(
                level: .error,
                category: category,
                event: event.description,
                operation: operation,
                status: status,
                errorType: errorType
            )
        )
    }

    /// A description of `error` that is safe to log: its type or domain and
    /// its numeric code, never its message or payload.
    public static func describe(_ error: Error) -> String {
        if let appError = error as? AppError {
            return "AppError." + appError.code
        }
        if error is CancellationError {
            return "CancellationError"
        }
        if error is DecodingError {
            return "DecodingError"
        }
        let nsError = error as NSError
        return nsError.domain + "." + String(nsError.code)
    }
}
