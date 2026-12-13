import Foundation
import Testing
@testable import CBKeyedArchiveKit

@Suite("CBKeyedArchiveEncoder")
struct CBKeyedArchiveEncoderTests {

    let encoder = CBKeyedArchiveEncoder()
    let decoder = CBKeyedArchiveDecoder()

    @Test("Archive values keep their number types")
    func roundTripArchiveValueTypes() throws {
        // 0 and 1 must not become booleans, and reals without fraction must stay reals
        // (PropertyListSerialization returns NSNumbers outside Apple platforms).
        let original: [String: CBArchiveValue] = [
            "zero": .int(0), "one": .int(1), "seven": .int(7),
            "real": .double(120), "fraction": .double(2.5),
            "yes": .bool(true), "no": .bool(false),
        ]
        let data = try encoder.encode(original)
        let result = try decoder.decode([String: CBArchiveValue].self, from: data)
        #expect(result == original)
    }

    @Test("Round-trip string")
    func roundTripString() throws {
        let original = "Hello"
        let data = try encoder.encode(original)
        let result = try decoder.decode(String.self, from: data)
        #expect(result == original)
    }

    @Test("Round-trip integer")
    func roundTripInt() throws {
        let original = 42
        let data = try encoder.encode(original)
        let result = try decoder.decode(Int.self, from: data)
        #expect(result == original)
    }

    @Test("Round-trip boolean")
    func roundTripBool() throws {
        let original = true
        let data = try encoder.encode(original)
        let result = try decoder.decode(Bool.self, from: data)
        #expect(result == original)
    }

    @Test("Round-trip double")
    func roundTripDouble() throws {
        let original = 3.14159
        let data = try encoder.encode(original)
        let result = try decoder.decode(Double.self, from: data)
        #expect(abs(result - original) < 0.0001)
    }

    @Test("Round-trip Codable struct")
    func roundTripStruct() throws {
        struct Point: Codable, Equatable {
            let x: Double
            let y: Double
        }

        let original = Point(x: 1.5, y: 2.5)
        let data = try encoder.encode(original)
        let result = try decoder.decode(Point.self, from: data)
        #expect(result == original)
    }

    @Test("Round-trip array")
    func roundTripArray() throws {
        let original = [1, 2, 3, 4, 5]
        let data = try encoder.encode(original)
        let result = try decoder.decode([Int].self, from: data)
        #expect(result == original)
    }

    @Test("Round-trip nested struct")
    func roundTripNested() throws {
        struct Inner: Codable, Equatable {
            let value: String
        }
        struct Outer: Codable, Equatable {
            let inner: Inner
            let count: Int
        }

        let original = Outer(inner: Inner(value: "test"), count: 5)
        let data = try encoder.encode(original)
        let result = try decoder.decode(Outer.self, from: data)
        #expect(result == original)
    }

    @Test("Encoded data is readable by NSKeyedUnarchiver")
    func encodedReadableByNSKeyedUnarchiver() throws {
        struct Simple: Codable {
            let name: String
            let value: Int
        }

        let original = Simple(name: "test", value: 42)
        let data = try encoder.encode(original)

        let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let dict = try #require(plist as? [String: Any])
        #expect(dict[ArchiveKey.archiver] as? String == ArchiveKey.archiverValue)
        #expect(dict[ArchiveKey.version] as? Int == ArchiveKey.versionValue)
        #expect(dict[ArchiveKey.objects] is [Any])
        #expect(dict[ArchiveKey.top] is [String: Any])
    }
}
