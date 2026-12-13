#if canImport(ObjectiveC)
// These tests compare with NSKeyedArchiver / NSKeyedUnarchiver through Objective-C classes,
// so they only run on Apple platforms.
import Foundation
import Testing
@testable import CBKeyedArchiveKit

// Objective-C stand-in that decodes like a typical NSCoding class.
@objc(CBKATestPerson) private final class TestPersonObjC: NSObject, NSCoding {
    var name: String?
    var age: Int32 = 0
    var weight: Float = 0
    var active: Bool = false
    var tags: [String]?
    var birthday: Date?
    var flag: NSNumber?
    var legacyFirst: Any?
    var legacySecond: Int32 = 0

    init?(coder: NSCoder) {
        name = coder.decodeObject(forKey: "Name") as? String
        age = coder.decodeInt32(forKey: "Age")
        weight = coder.decodeFloat(forKey: "Weight")
        active = coder.decodeBool(forKey: "Active")
        tags = coder.decodeObject(forKey: "Tags") as? [String]
        birthday = coder.decodeObject(forKey: "Birthday") as? Date
        flag = coder.decodeObject(forKey: "Flag") as? NSNumber
    }

    func encode(with coder: NSCoder) {}
}

private struct TestPerson: Codable, Equatable, CBKeyedArchiveClass {
    var archiveClassHierarchy: [String] { ["TestPerson", "TestBase"] }

    var name: String
    var age: Int
    var weight: Float
    var active: Bool
    var tags: [String]
    var birthday: Date?
    var flag: CBArchiveValue

    enum CodingKeys: String, CodingKey {
        case name = "Name", age = "Age", weight = "Weight", active = "Active"
        case tags = "Tags", birthday = "Birthday", flag = "Flag"
    }
}

private func unarchive(_ data: Data, classes: [String: AnyClass] = [:]) throws -> Any? {
    let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
    unarchiver.requiresSecureCoding = false
    for (name, cls) in classes {
        unarchiver.setClass(cls, forClassName: name)
    }
    defer { unarchiver.finishDecoding() }
    return unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey)
}

@Suite("NSKeyedArchiver compatibility")
struct CBKeyedArchiveCompatibilityTests {
    let encoder = CBKeyedArchiveEncoder()
    let decoder = CBKeyedArchiveDecoder()

    @Test("Dictionaries and arrays are readable by NSKeyedUnarchiver")
    func collections() throws {
        let value: [String: [Int]] = ["a": [1, 2], "b": []]
        let data = try encoder.encode(value)
        let result = try #require(try unarchive(data) as? NSDictionary)
        #expect(result["a"] as? [Int] == [1, 2])
        #expect(result["b"] as? [Int] == [])
    }

    @Test("Structs become NSDictionary")
    func structAsDictionary() throws {
        struct Info: Codable { var Title: String; var Count: Int }
        let data = try encoder.encode(Info(Title: "x", Count: 3))
        let result = try #require(try unarchive(data) as? NSDictionary)
        #expect(result["Title"] as? String == "x")
        #expect(result["Count"] as? Int == 3)
    }

    @Test("Class objects carry $class and inline scalars")
    func classObject() throws {
        let date = Date(timeIntervalSinceReferenceDate: 12345)
        let person = TestPerson(name: "Ada", age: 36, weight: 1.5, active: true, tags: ["x", "y"],
                                birthday: date, flag: .bool(true))
        let data = try encoder.encode(person)
        let result = try #require(try unarchive(data, classes: ["TestPerson": TestPersonObjC.self]) as? TestPersonObjC)
        #expect(result.name == "Ada")
        #expect(result.age == 36)
        #expect(result.weight == 1.5)
        #expect(result.active)
        #expect(result.tags == ["x", "y"])
        #expect(result.birthday == date)
        #expect(result.flag == true)

        let registry = CBKeyedArchiveClassRegistry.default
        registry.register(TestPerson.self, forClassName: "TestPerson")
        let roundTrip = try CBKeyedArchiveDecoder(registry: registry).decode(TestPerson.self, from: data)
        #expect(roundTrip == person)

        let plist = try #require(try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any])
        let objects = try #require(plist["$objects"] as? [Any])
        let classInfo = objects.compactMap { $0 as? [String: Any] }.first { $0["$classname"] as? String == "TestPerson" }
        #expect(classInfo?["$classes"] as? [String] == ["TestPerson", "TestBase", "NSObject"])
    }

    @Test("Nil values are encoded as $null")
    func nilValue() throws {
        struct Holder: Codable, CBKeyedArchiveClass {
            var archiveClassHierarchy: [String] { ["TestPerson"] }
            var Name: String?
            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encodeNil(forKey: .Name)
            }
        }
        let data = try encoder.encode(Holder(Name: nil))
        let result = try #require(try unarchive(data, classes: ["TestPerson": TestPersonObjC.self]) as? TestPersonObjC)
        #expect(result.name == nil)
    }

    @Test("CBArchiveValue keeps number types")
    func archiveValueTypes() throws {
        let value: CBArchiveValue = .dictionary([
            "b": .bool(true), "i": .int(7), "d": .double(2.5), "s": .string("x"),
            "data": .data(Data([1, 2])), "date": .date(Date(timeIntervalSinceReferenceDate: 9)),
            "set": .indexSet(IndexSet([0, 2, 3, 7])), "array": .array([.int(1), .bool(false)]),
        ])
        let data = try encoder.encode(value)

        let result = try #require(try unarchive(data) as? NSDictionary)
        let b = try #require(result["b"] as? NSNumber)
        #expect(CFGetTypeID(b) == CFBooleanGetTypeID())
        let d = try #require(result["d"] as? NSNumber)
        #expect(CFNumberIsFloatType(d))
        #expect((result["set"] as? IndexSet) == IndexSet([0, 2, 3, 7]))

        let decoded = try decoder.decode(CBArchiveValue.self, from: data)
        #expect(decoded == value)
    }

    @Test("NSIndexSet with multiple ranges written by NSKeyedArchiver decodes")
    func multiRangeIndexSet() throws {
        var set = IndexSet([1, 2, 3, 10, 200, 201])
        set.insert(integersIn: 1000..<1300)
        let data = try NSKeyedArchiver.archivedData(withRootObject: NSMutableIndexSet(indexSet: set), requiringSecureCoding: false)
        #expect(try decoder.decode(IndexSet.self, from: data) == set)
        #expect(try decoder.decode(CBArchiveValue.self, from: data) == .indexSet(set))
        #expect(try decoder.decode([Int].self, from: data) == Array(set))
    }

    @Test("NSKeyedArchiver archives round-trip through CBArchiveValue")
    func foundationRoundTrip() throws {
        let original: NSDictionary = [
            "bool": true, "int": 3, "real": 0.25, "string": "s",
            "array": [1, "two"], "date": Date(timeIntervalSinceReferenceDate: 1),
        ]
        let data = try NSKeyedArchiver.archivedData(withRootObject: original, requiringSecureCoding: false)
        let value = try decoder.decode(CBArchiveValue.self, from: data)
        let reencoded = try encoder.encode(value)
        let result = try #require(try unarchive(reencoded) as? NSDictionary)
        #expect(result == original)
    }
}
#endif
