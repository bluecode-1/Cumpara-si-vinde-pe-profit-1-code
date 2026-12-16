import Foundation

/// Runs an operation with a time limit.
public enum Deadline {
    /// Returns the result of `operation`, or throws `AppError.timeout` when it
    /// has not finished within `seconds`. On timeout the operation is
    /// cancelled, but this function returns right away without waiting for
    /// it to wind down (a refresh in progress, for example, is not waited for).
    public static func run<Value: Sendable>(
        seconds: TimeInterval,
        _ operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        let gate = ResumeGate<Value>()
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Value, Error>) in
            gate.set(continuation)
            let work = Task {
                do {
                    let value = try await operation()
                    gate.resume(with: .success(value))
                } catch {
                    gate.resume(with: .failure(error))
                }
            }
            Task {
                let nanoseconds = UInt64(max(0, seconds) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanoseconds)
                if gate.resume(with: .failure(AppError.timeout)) {
                    work.cancel()
                }
            }
        }
    }
}

/// Resumes a continuation exactly once, from whichever side finishes first.
private final class ResumeGate<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?

    func set(_ continuation: CheckedContinuation<Value, Error>) {
        lock.lock()
        defer { lock.unlock() }
        self.continuation = continuation
    }

    /// Returns `true` if this call resumed the continuation.
    @discardableResult
    func resume(with result: Result<Value, Error>) -> Bool {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        guard let continuation else {
            return false
        }
        continuation.resume(with: result)
        return true
    }
}
