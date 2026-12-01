import Foundation

/// A type that is written as an Objective-C object (with `$class` information) instead of a
/// plain `NSDictionary` when encoded with ``CBKeyedArchiveEncoder``.
///
/// The hierarchy starts with the class name itself, followed by its superclasses,
/// e.g. `["ProVocChapter", "ProVocSource", "NSObject"]`. If the hierarchy does not end with
/// `NSObject`, it is appended automatically.
///
/// Inside an object, `Bool`, integer and floating point values that are encoded with the keyed
/// container's primitive `encode` methods are stored inline (like `-encodeInt:forKey:`),
/// everything else is stored as an object reference (like `-encodeObject:forKey:`).
/// Wrap a number in ``CBArchiveValue`` to store it as an object reference (`NSNumber`).
public protocol CBKeyedArchiveClass {
    var archiveClassHierarchy: [String] { get }
}

/// Encodes `Encodable` values into an `NSKeyedArchiver` compatible archive without using
/// `NSKeyedArchiver`.
///
/// Mapping:
/// - keyed containers of ``CBKeyedArchiveClass`` values → objects with `$class`
/// - other keyed containers (structs, `[String: T]`) → `NSDictionary`
/// - unkeyed containers → `NSArray`
/// - `Date` → `NSDate`, `Data` → `NSData`, `IndexSet` → `NSIndexSet`, `String` → `NSString`
/// - ``CBArchiveValue`` → the exact Foundation type it represents
public final class CBKeyedArchiveEncoder: Sendable {
    public let registry: CBKeyedArchiveClassRegistry
    public let outputFormat: PropertyListSerialization.PropertyListFormat

    public init(registry: CBKeyedArchiveClassRegistry = .default,
                outputFormat: PropertyListSerialization.PropertyListFormat = .binary) {
        self.registry = registry
        self.outputFormat = outputFormat
    }

    public func encode<T: Encodable>(_ value: T) throws -> Data {
        let root = try _box(value, codingPath: [])
        let serializer = _ArchiveSerializer()
        let rootRef = serializer.reference(for: root, inObject: false)

        let archive: [String: Any] = [
            ArchiveKey.archiver: ArchiveKey.archiverValue,
            ArchiveKey.version: ArchiveKey.versionValue,
            ArchiveKey.top: [ArchiveKey.root: rootRef],
            ArchiveKey.objects: serializer.objects,
        ]

        // `{"CF$UID": n}` dictionaries are turned into real UID values by the XML parser.
        // Re-serialising the parsed property list keeps them as UIDs in every format.
        let xml = try PropertyListSerialization.data(fromPropertyList: archive, format: .xml, options: 0)
        if outputFormat == .xml {
            return xml
        }
        let parsed = try PropertyListSerialization.propertyList(from: xml, options: [], format: nil)
        return try PropertyListSerialization.data(fromPropertyList: parsed, format: outputFormat, options: 0)
    }
}

// MARK: - Node Tree

enum _Scalar {
    case bool(Bool)
    case int(Int)
    case real(Double)

    var plistValue: Any {
        switch self {
        case .bool(let value): return value
        case .int(let value): return value
        case .real(let value): return value
        }
    }
}

final class _KeyedBox {
    /// `nil` → NSDictionary, otherwise the class hierarchy of an object.
    let classHierarchy: [String]?
    private(set) var keys: [String] = []
    private var values: [String: _NodeRef] = [:]

    init(classHierarchy: [String]?) {
        self.classHierarchy = classHierarchy
    }

    func set(_ ref: _NodeRef, forKey key: String) {
        if values[key] == nil {
            keys.append(key)
        }
        values[key] = ref
    }

    var fields: [(String, _NodeRef)] {
        keys.map { ($0, values[$0]!) }
    }
}

final class _ArrayBox {
    var items: [_NodeRef] = []
}

enum _Node {
    case null
    case scalar(_Scalar, inline: Bool)
    case string(String)
    case data(Data)
    case date(Date)
    case indexSet(IndexSet)
    case array(_ArrayBox)
    case keyed(_KeyedBox)
}

final class _NodeRef {
    var node: _Node

    init(_ node: _Node = .null) {
        self.node = node
    }
}

func _node(for value: CBArchiveValue) -> _Node {
    switch value {
    case .null: return .null
    case .bool(let v): return .scalar(.bool(v), inline: false)
    case .int(let v): return .scalar(.int(v), inline: false)
    case .double(let v): return .scalar(.real(v), inline: false)
    case .string(let v): return .string(v)
    case .data(let v): return .data(v)
    case .date(let v): return .date(v)
    case .indexSet(let v): return .indexSet(v)
    case .array(let values):
        let box = _ArrayBox()
        box.items = values.map { _NodeRef(_node(for: $0)) }
        return .array(box)
    case .dictionary(let dict):
        let box = _KeyedBox(classHierarchy: nil)
        for key in dict.keys.sorted() {
            box.set(_NodeRef(_node(for: dict[key]!)), forKey: key)
        }
        return .keyed(box)
    }
}

/// Converts an arbitrary `Encodable` value into a node.
func _box<T: Encodable>(_ value: T, codingPath: [any CodingKey]) throws -> _NodeRef {
    switch value {
    case let v as CBArchiveValue: return _NodeRef(_node(for: v))
    case let v as String: return _NodeRef(.string(v))
    case let v as Bool: return _NodeRef(.scalar(.bool(v), inline: false))
    case let v as Int: return _NodeRef(.scalar(.int(v), inline: false))
    case let v as Int8: return _NodeRef(.scalar(.int(Int(v)), inline: false))
    case let v as Int16: return _NodeRef(.scalar(.int(Int(v)), inline: false))
    case let v as Int32: return _NodeRef(.scalar(.int(Int(v)), inline: false))
    case let v as Int64: return _NodeRef(.scalar(.int(Int(truncatingIfNeeded: v)), inline: false))
    case let v as UInt: return _NodeRef(.scalar(.int(Int(truncatingIfNeeded: v)), inline: false))
    case let v as UInt8: return _NodeRef(.scalar(.int(Int(v)), inline: false))
    case let v as UInt16: return _NodeRef(.scalar(.int(Int(v)), inline: false))
    case let v as UInt32: return _NodeRef(.scalar(.int(Int(v)), inline: false))
    case let v as UInt64: return _NodeRef(.scalar(.int(Int(truncatingIfNeeded: v)), inline: false))
    case let v as Double: return _NodeRef(.scalar(.real(v), inline: false))
    case let v as Float: return _NodeRef(.scalar(.real(Double(v)), inline: false))
    case let v as Data: return _NodeRef(.data(v))
    case let v as Date: return _NodeRef(.date(v))
    case let v as IndexSet: return _NodeRef(.indexSet(v))
    case let v as URL: return _NodeRef(.string(v.absoluteString))
    default:
        let ref = _NodeRef()
        let classHierarchy = (value as? CBKeyedArchiveClass)?.archiveClassHierarchy
        let encoder = _ArchiveEncoderImpl(ref: ref, classHierarchy: classHierarchy, codingPath: codingPath)
        try value.encode(to: encoder)
        return ref
    }
}

// MARK: - Serializer

final class _ArchiveSerializer {
    private(set) var objects: [Any] = [ArchiveKey.null]
    private var classIndices: [[String]: Int] = [:]

    private func uid(_ index: Int) -> [String: Any] {
        ["CF$UID": index]
    }

    private func add(_ object: Any) -> Int {
        objects.append(object)
        return objects.count - 1
    }

    private func classReference(_ hierarchy: [String]) -> [String: Any] {
        var hierarchy = hierarchy
        if hierarchy.last != "NSObject" {
            hierarchy.append("NSObject")
        }
        if let index = classIndices[hierarchy] {
            return uid(index)
        }
        let index = add([
            ArchiveKey.className: hierarchy[0],
            ArchiveKey.classes: hierarchy,
        ] as [String: Any])
        classIndices[hierarchy] = index
        return uid(index)
    }

    /// Returns the value to store for `ref`: either an inline plist value (only for inline
    /// scalars inside objects) or a UID reference into `$objects`.
    func reference(for ref: _NodeRef, inObject: Bool) -> Any {
        switch ref.node {
        case .null:
            return uid(0)

        case .scalar(let scalar, let inline):
            if inline && inObject {
                return scalar.plistValue
            }
            return uid(add(scalar.plistValue))

        case .string(let string):
            return uid(add(string))

        case .data(let data):
            return uid(add(data))

        case .date(let date):
            return uid(add([
                ArchiveKey.nsTime: date.timeIntervalSinceReferenceDate,
                ArchiveKey.classKey: classReference(["NSDate", "NSObject"]),
            ] as [String: Any]))

        case .indexSet(let indexSet):
            var dict: [String: Any] = [ArchiveKey.classKey: classReference(["NSIndexSet", "NSObject"])]
            let ranges = Array(indexSet.rangeView)
            dict["NSRangeCount"] = ranges.count
            if ranges.count == 1, let range = ranges.first {
                dict["NSLocation"] = range.lowerBound
                dict["NSLength"] = range.count
            } else if ranges.count > 1 {
                dict["NSRangeData"] = uid(add([
                    ArchiveKey.nsData: _IndexSetRangeData.encode(ranges),
                    ArchiveKey.classKey: classReference(["NSMutableData", "NSData", "NSObject"]),
                ] as [String: Any]))
            }
            return uid(add(dict))

        case .array(let box):
            let index = add(ArchiveKey.null) // reserve slot
            let items = box.items.map { reference(for: $0, inObject: false) }
            objects[index] = [
                ArchiveKey.nsObjects: items,
                ArchiveKey.classKey: classReference(["NSArray", "NSObject"]),
            ] as [String: Any]
            return uid(index)

        case .keyed(let box):
            let index = add(ArchiveKey.null) // reserve slot
            if let hierarchy = box.classHierarchy {
                var dict: [String: Any] = [:]
                for (key, value) in box.fields {
                    dict[key] = reference(for: value, inObject: true)
                }
                dict[ArchiveKey.classKey] = classReference(hierarchy)
                objects[index] = dict
            } else {
                var keys: [Any] = []
                var values: [Any] = []
                for (key, value) in box.fields {
                    keys.append(uid(add(key)))
                    values.append(reference(for: value, inObject: false))
                }
                objects[index] = [
                    ArchiveKey.nsKeys: keys,
                    ArchiveKey.nsObjects: values,
                    ArchiveKey.classKey: classReference(["NSDictionary", "NSObject"]),
                ] as [String: Any]
            }
            return uid(index)
        }
    }
}

// MARK: - Encoder Implementation

final class _ArchiveEncoderImpl: Encoder {
    let ref: _NodeRef
    let classHierarchy: [String]?
    var codingPath: [any CodingKey]
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    init(ref: _NodeRef, classHierarchy: [String]?, codingPath: [any CodingKey]) {
        self.ref = ref
        self.classHierarchy = classHierarchy
        self.codingPath = codingPath
    }

    func keyedBox() -> _KeyedBox {
        if case .keyed(let box) = ref.node {
            return box
        }
        let box = _KeyedBox(classHierarchy: classHierarchy)
        ref.node = .keyed(box)
        return box
    }

    func arrayBox() -> _ArrayBox {
        if case .array(let box) = ref.node {
            return box
        }
        let box = _ArrayBox()
        ref.node = .array(box)
        return box
    }

    func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        KeyedEncodingContainer(_ArchiveKeyedEncodingContainer<Key>(box: keyedBox(), codingPath: codingPath))
    }

    func unkeyedContainer() -> any UnkeyedEncodingContainer {
        _ArchiveUnkeyedEncodingContainer(box: arrayBox(), codingPath: codingPath)
    }

    func singleValueContainer() -> any SingleValueEncodingContainer {
        _ArchiveSingleValueEncodingContainer(ref: ref, codingPath: codingPath)
    }
}

// MARK: - Keyed Encoding Container

struct _ArchiveKeyedEncodingContainer<Key: CodingKey>: KeyedEncodingContainerProtocol {
    let box: _KeyedBox
    var codingPath: [any CodingKey]

    private func set(_ node: _Node, _ key: Key) {
        box.set(_NodeRef(node), forKey: key.stringValue)
    }

    mutating func encodeNil(forKey key: Key) throws { set(.null, key) }
    mutating func encode(_ value: Bool, forKey key: Key) throws { set(.scalar(.bool(value), inline: true), key) }
    mutating func encode(_ value: String, forKey key: Key) throws { set(.string(value), key) }
    mutating func encode(_ value: Double, forKey key: Key) throws { set(.scalar(.real(value), inline: true), key) }
    mutating func encode(_ value: Float, forKey key: Key) throws { set(.scalar(.real(Double(value)), inline: true), key) }
    mutating func encode(_ value: Int, forKey key: Key) throws { set(.scalar(.int(value), inline: true), key) }
    mutating func encode(_ value: Int8, forKey key: Key) throws { set(.scalar(.int(Int(value)), inline: true), key) }
    mutating func encode(_ value: Int16, forKey key: Key) throws { set(.scalar(.int(Int(value)), inline: true), key) }
    mutating func encode(_ value: Int32, forKey key: Key) throws { set(.scalar(.int(Int(value)), inline: true), key) }
    mutating func encode(_ value: Int64, forKey key: Key) throws { set(.scalar(.int(Int(truncatingIfNeeded: value)), inline: true), key) }
    mutating func encode(_ value: UInt, forKey key: Key) throws { set(.scalar(.int(Int(truncatingIfNeeded: value)), inline: true), key) }
    mutating func encode(_ value: UInt8, forKey key: Key) throws { set(.scalar(.int(Int(value)), inline: true), key) }
    mutating func encode(_ value: UInt16, forKey key: Key) throws { set(.scalar(.int(Int(value)), inline: true), key) }
    mutating func encode(_ value: UInt32, forKey key: Key) throws { set(.scalar(.int(Int(value)), inline: true), key) }
    mutating func encode(_ value: UInt64, forKey key: Key) throws { set(.scalar(.int(Int(truncatingIfNeeded: value)), inline: true), key) }

    mutating func encode<T: Encodable>(_ value: T, forKey key: Key) throws {
        box.set(try _box(value, codingPath: codingPath + [key]), forKey: key.stringValue)
    }

    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) -> KeyedEncodingContainer<NestedKey> {
        let nested = _KeyedBox(classHierarchy: nil)
        box.set(_NodeRef(.keyed(nested)), forKey: key.stringValue)
        return KeyedEncodingContainer(_ArchiveKeyedEncodingContainer<NestedKey>(box: nested, codingPath: codingPath + [key]))
    }

    mutating func nestedUnkeyedContainer(forKey key: Key) -> any UnkeyedEncodingContainer {
        let nested = _ArrayBox()
        box.set(_NodeRef(.array(nested)), forKey: key.stringValue)
        return _ArchiveUnkeyedEncodingContainer(box: nested, codingPath: codingPath + [key])
    }

    mutating func superEncoder() -> any Encoder {
        // Keyed archives have no separate super storage: superclass fields share the object.
        let ref = _NodeRef(.keyed(box))
        return _ArchiveEncoderImpl(ref: ref, classHierarchy: box.classHierarchy, codingPath: codingPath)
    }

    mutating func superEncoder(forKey key: Key) -> any Encoder {
        let ref = _NodeRef()
        box.set(ref, forKey: key.stringValue)
        return _ArchiveEncoderImpl(ref: ref, classHierarchy: nil, codingPath: codingPath + [key])
    }
}

// MARK: - Unkeyed Encoding Container

struct _ArchiveUnkeyedEncodingContainer: UnkeyedEncodingContainer {
    let box: _ArrayBox
    var codingPath: [any CodingKey]
    var count: Int { box.items.count }

    private func append(_ node: _Node) {
        box.items.append(_NodeRef(node))
    }

    mutating func encodeNil() throws { append(.null) }
    mutating func encode(_ value: Bool) throws { append(.scalar(.bool(value), inline: false)) }
    mutating func encode(_ value: String) throws { append(.string(value)) }
    mutating func encode(_ value: Double) throws { append(.scalar(.real(value), inline: false)) }
    mutating func encode(_ value: Float) throws { append(.scalar(.real(Double(value)), inline: false)) }
    mutating func encode(_ value: Int) throws { append(.scalar(.int(value), inline: false)) }
    mutating func encode(_ value: Int8) throws { append(.scalar(.int(Int(value)), inline: false)) }
    mutating func encode(_ value: Int16) throws { append(.scalar(.int(Int(value)), inline: false)) }
    mutating func encode(_ value: Int32) throws { append(.scalar(.int(Int(value)), inline: false)) }
    mutating func encode(_ value: Int64) throws { append(.scalar(.int(Int(truncatingIfNeeded: value)), inline: false)) }
    mutating func encode(_ value: UInt) throws { append(.scalar(.int(Int(truncatingIfNeeded: value)), inline: false)) }
    mutating func encode(_ value: UInt8) throws { append(.scalar(.int(Int(value)), inline: false)) }
    mutating func encode(_ value: UInt16) throws { append(.scalar(.int(Int(value)), inline: false)) }
    mutating func encode(_ value: UInt32) throws { append(.scalar(.int(Int(value)), inline: false)) }
    mutating func encode(_ value: UInt64) throws { append(.scalar(.int(Int(truncatingIfNeeded: value)), inline: false)) }

    mutating func encode<T: Encodable>(_ value: T) throws {
        box.items.append(try _box(value, codingPath: codingPath))
    }

    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) -> KeyedEncodingContainer<NestedKey> {
        let nested = _KeyedBox(classHierarchy: nil)
        box.items.append(_NodeRef(.keyed(nested)))
        return KeyedEncodingContainer(_ArchiveKeyedEncodingContainer<NestedKey>(box: nested, codingPath: codingPath))
    }

    mutating func nestedUnkeyedContainer() -> any UnkeyedEncodingContainer {
        let nested = _ArrayBox()
        box.items.append(_NodeRef(.array(nested)))
        return _ArchiveUnkeyedEncodingContainer(box: nested, codingPath: codingPath)
    }

    mutating func superEncoder() -> any Encoder {
        let ref = _NodeRef()
        box.items.append(ref)
        return _ArchiveEncoderImpl(ref: ref, classHierarchy: nil, codingPath: codingPath)
    }
}

// MARK: - Single Value Encoding Container

struct _ArchiveSingleValueEncodingContainer: SingleValueEncodingContainer {
    let ref: _NodeRef
    var codingPath: [any CodingKey]

    private func set(_ node: _Node) {
        ref.node = node
    }

    mutating func encodeNil() throws { set(.null) }
    mutating func encode(_ value: Bool) throws { set(.scalar(.bool(value), inline: false)) }
    mutating func encode(_ value: String) throws { set(.string(value)) }
    mutating func encode(_ value: Double) throws { set(.scalar(.real(value), inline: false)) }
    mutating func encode(_ value: Float) throws { set(.scalar(.real(Double(value)), inline: false)) }
    mutating func encode(_ value: Int) throws { set(.scalar(.int(value), inline: false)) }
    mutating func encode(_ value: Int8) throws { set(.scalar(.int(Int(value)), inline: false)) }
    mutating func encode(_ value: Int16) throws { set(.scalar(.int(Int(value)), inline: false)) }
    mutating func encode(_ value: Int32) throws { set(.scalar(.int(Int(value)), inline: false)) }
    mutating func encode(_ value: Int64) throws { set(.scalar(.int(Int(truncatingIfNeeded: value)), inline: false)) }
    mutating func encode(_ value: UInt) throws { set(.scalar(.int(Int(truncatingIfNeeded: value)), inline: false)) }
    mutating func encode(_ value: UInt8) throws { set(.scalar(.int(Int(value)), inline: false)) }
    mutating func encode(_ value: UInt16) throws { set(.scalar(.int(Int(value)), inline: false)) }
    mutating func encode(_ value: UInt32) throws { set(.scalar(.int(Int(value)), inline: false)) }
    mutating func encode(_ value: UInt64) throws { set(.scalar(.int(Int(truncatingIfNeeded: value)), inline: false)) }

    mutating func encode<T: Encodable>(_ value: T) throws {
        set(try _box(value, codingPath: codingPath).node)
    }
}

// MARK: - NSIndexSet range data

/// `NSIndexSet` archives with more than one range store them in `NSRangeData` as a sequence of
/// unsigned LEB128 encoded (location, length) pairs.
enum _IndexSetRangeData {
    static func encode(_ ranges: [Range<Int>]) -> Data {
        var data = Data()
        for range in ranges {
            appendVarint(UInt64(range.lowerBound), to: &data)
            appendVarint(UInt64(range.count), to: &data)
        }
        return data
    }

    static func decode(_ data: Data) -> [Range<Int>] {
        var numbers: [Int] = []
        var current: UInt64 = 0
        var shift: UInt64 = 0
        for byte in data {
            current |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 {
                numbers.append(Int(current))
                current = 0
                shift = 0
            } else {
                shift += 7
            }
        }
        var ranges: [Range<Int>] = []
        var index = 0
        while index + 1 < numbers.count {
            let location = numbers[index]
            let length = numbers[index + 1]
            if length > 0 {
                ranges.append(location..<(location + length))
            }
            index += 2
        }
        return ranges
    }

    private static func appendVarint(_ value: UInt64, to data: inout Data) {
        var value = value
        repeat {
            var byte = UInt8(value & 0x7F)
            value >>= 7
            if value != 0 {
                byte |= 0x80
            }
            data.append(byte)
        } while value != 0
    }
}
