import Foundation
import Testing
@testable import CBKeyedArchiveKit

private func archiveData(_ object: Any) throws -> Data {
    try NSKeyedArchiver.archivedData(withRootObject: object, requiringSecureCoding: false)
}

@Suite("CBKeyedArchiveDecoder")
struct CBKeyedArchiveDecoderTests {

    let decoder = CBKeyedArchiveDecoder()

    @Test("Decode archived string")
    func decodeString() throws {
        let data = try archiveData("Hello, World!")
        let result = try decoder.decode(String.self, from: data)
        #expect(result == "Hello, World!")
    }

    @Test("Decode archived integer")
    func decodeInteger() throws {
        let data = try archiveData(NSNumber(value: 42))
        let result = try decoder.decode(Int.self, from: data)
        #expect(result == 42)
    }

    @Test("Decode archived double")
    func decodeDouble() throws {
        let data = try archiveData(NSNumber(value: 3.14))
        let result = try decoder.decode(Double.self, from: data)
        #expect(abs(result - 3.14) < 0.001)
    }

    @Test("Decode archived boolean")
    func decodeBool() throws {
        let data = try archiveData(NSNumber(value: true))
        let result = try decoder.decode(Bool.self, from: data)
        #expect(result == true)
    }

    @Test("Decode archived data")
    func decodeData() throws {
        let original = Data([0x01, 0x02, 0x03, 0x04])
        let data = try archiveData(original)
        let result = try decoder.decode(Data.self, from: data)
        #expect(result == original)
    }

    @Test("Decode archived date")
    func decodeDate() throws {
        let original = Date(timeIntervalSinceReferenceDate: 700000000)
        let data = try archiveData(original)
        let result = try decoder.decode(Date.self, from: data)
        #expect(abs(result.timeIntervalSinceReferenceDate - original.timeIntervalSinceReferenceDate) < 0.001)
    }

    @Test("Decode archived array of strings")
    func decodeStringArray() throws {
        let original: NSArray = ["apple", "banana", "cherry"]
        let data = try archiveData(original)
        let result = try decoder.decode([String].self, from: data)
        #expect(result == ["apple", "banana", "cherry"])
    }

    @Test("Decode archived dictionary")
    func decodeDictionary() throws {
        let original: NSDictionary = ["name": "Alice", "city": "Wonderland"]
        let data = try archiveData(original)
        let result = try decoder.decode([String: String].self, from: data)
        #expect(result["name"] == "Alice")
        #expect(result["city"] == "Wonderland")
    }

    @Test("Decode archived array of integers")
    func decodeIntArray() throws {
        let original: NSArray = [1, 2, 3, 4, 5]
        let data = try archiveData(original)
        let result = try decoder.decode([Int].self, from: data)
        #expect(result == [1, 2, 3, 4, 5])
    }

    @Test("Decode nested dictionary")
    func decodeNestedDictionary() throws {
        let original: NSDictionary = [
            "person": ["name": "Bob", "age": 30] as NSDictionary,
        ]
        let data = try archiveData(original)
        let result = try decoder.decode([String: [String: String]].self, from: data)
        #expect(result["person"]?["name"] == "Bob")
    }

    @Test("Decode custom Codable type")
    func decodeCustomType() throws {
        struct Person: Codable, Equatable {
            let name: String
            let age: Int
        }

        let registry = CBKeyedArchiveClassRegistry.default
        registry.register(Person.self, forClassName: "Person")

        let original: NSDictionary = ["name": "Alice", "age": 30]
        let data = try archiveData(original)

        let customDecoder = CBKeyedArchiveDecoder(registry: registry)
        let dict = try customDecoder.decode([String: String].self, from: data)
        #expect(dict["name"] == "Alice")
    }

    @Test("Invalid archive throws error")
    func invalidArchive() throws {
        let badData = Data("not a plist".utf8)
        #expect(throws: (any Error).self) {
            try decoder.decode(String.self, from: badData)
        }
    }

    @Test("Decode URL")
    func decodeURL() throws {
        let original = URL(string: "https://example.com/path")!
        let data = try archiveData(original as NSURL)
        let result = try decoder.decode(String.self, from: data)
        #expect(result == "https://example.com/path")
    }

    @Test("Decode UUID")
    func decodeUUID() throws {
        let original = UUID()
        let data = try archiveData(original as NSUUID)
        let result = try decoder.decode(String.self, from: data)
        #expect(result == original.uuidString)
    }

    @Test("Resolve cycles as null")
    func resolveCycleAsNull() throws {
        let cycleUID = UID.createUID(value: 1)
        let cyclicObject: [String: Any] = ["self": cycleUID]
        let rawArchive: [String: Any] = [
            ArchiveKey.archiver: ArchiveKey.archiverValue,
            ArchiveKey.version: ArchiveKey.versionValue,
            ArchiveKey.objects: [ArchiveKey.null, cyclicObject],
            ArchiveKey.top: [ArchiveKey.root: cycleUID]
        ]

        let resolver = try ObjectGraphResolver(rawArchive: rawArchive, registry: .default)
        let top = rawArchive[ArchiveKey.top] as? [String: Any]
        let resolved = try resolver.resolve(top: try #require(top))
        let resolvedDict = try #require(resolved as? [String: Any])
        #expect(resolvedDict["self"] is NSNull)
    }
}
