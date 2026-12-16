import Core
import XCTest

/// Runs every vector of `api/test-vectors` (copied into `TestVectors` by
/// `ios/Scripts/sync-fixtures.sh`) against the validators. The same files
/// are used by the Android and Flutter test suites.
final class SharedTestVectorTests: XCTestCase {
    private struct VectorFile: Decodable {
        let cases: [Vector]
    }

    private struct Vector: Decodable {
        let input: String
        let normalized: String?
    }

    private func loadVectors(_ name: String) throws -> [Vector] {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "TestVectors"),
            "Missing test vector file \(name).json"
        )
        let file = try JSONDecoder().decode(VectorFile.self, from: Data(contentsOf: url))
        XCTAssertFalse(file.cases.isEmpty)
        return file.cases
    }

    /// Compares scalar by scalar: `String` equality uses canonical
    /// equivalence, which would hide a normalisation the rule forbids.
    private func scalars(_ text: String?) -> [UInt32]? {
        text.map { $0.unicodeScalars.map(\.value) }
    }

    /// A readable form of the input for failure messages (code points only).
    private func describe(_ text: String) -> String {
        text.unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " ")
    }

    func testPhoneNumberVectors() throws {
        let vectors = try loadVectors("phone_number")
        for vector in vectors {
            let result = PhoneNumberNormalizer.normalize(vector.input)
            XCTAssertEqual(scalars(result), scalars(vector.normalized), "input: \(describe(vector.input))")
            XCTAssertEqual(
                PhoneNumberNormalizer.isValid(vector.input),
                vector.normalized != nil,
                "input: \(describe(vector.input))"
            )
        }
    }

    func testDisplayNameVectors() throws {
        let vectors = try loadVectors("display_name")
        for vector in vectors {
            let result = DisplayNameValidator.validated(vector.input)
            XCTAssertEqual(scalars(result), scalars(vector.normalized), "input: \(describe(vector.input))")
            XCTAssertEqual(
                DisplayNameValidator.isValid(vector.input),
                vector.normalized != nil,
                "input: \(describe(vector.input))"
            )
        }
    }
}
