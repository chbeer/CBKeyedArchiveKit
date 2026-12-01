import Foundation

public final class CBKeyedArchiveDecoder: Sendable {
    public let registry: CBKeyedArchiveClassRegistry

    public init(registry: CBKeyedArchiveClassRegistry = .default) {
        self.registry = registry
    }

    public func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let rawArchive = plist as? [String: Any] else {
            throw CBKeyedArchiveError.invalidArchive
        }
        guard let top = rawArchive[ArchiveKey.top] as? [String: Any] else {
            throw CBKeyedArchiveError.invalidArchive
        }
        let resolver = try ObjectGraphResolver(rawArchive: rawArchive, registry: registry)
        let resolved = try resolver.resolve(top: top)
        return try _decodeValue(T.self, from: resolved, codingPath: [])
    }
}

/// Decodes `T` from a resolved archive value, handling Foundation types that are stored
/// natively in archives.
func _decodeValue<T: Decodable>(_ type: T.Type, from value: Any, codingPath: [any CodingKey]) throws -> T {
    if type == Data.self, let data = value as? Data {
        return data as! T
    }
    if type == Date.self, let date = value as? Date {
        return date as! T
    }
    if type == IndexSet.self {
        if let indexSet = value as? IndexSet {
            return indexSet as! T
        }
        if let array = value as? [Any] {
            return IndexSet(array.compactMap { ($0 as? NSNumber)?.intValue }) as! T
        }
    }
    if type == URL.self, let str = value as? String, let url = URL(string: str) {
        return url as! T
    }
    if type == UUID.self, let str = value as? String, let uuid = UUID(uuidString: str) {
        return uuid as! T
    }
    return try T(from: _ArchiveDecoder(value: value, codingPath: codingPath))
}

// MARK: - Internal Decoder

struct _ArchiveDecoder: Decoder {
    let value: Any
    var codingPath: [any CodingKey]
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        guard let dict = value as? [String: Any] else {
            throw CBKeyedArchiveError.typeMismatch(
                expected: "Dictionary",
                actual: String(describing: Swift.type(of: value)),
                codingPath: codingPath
            )
        }
        return KeyedDecodingContainer(_ArchiveKeyedContainer<Key>(dict: dict, codingPath: codingPath))
    }

    func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        // Data.init(from:) uses unkeyedContainer to decode bytes
        if let data = value as? Data {
            let bytes: [Any] = data.map { $0 as Any }
            return _ArchiveUnkeyedContainer(array: bytes, codingPath: codingPath)
        }
        if let indexSet = value as? IndexSet {
            return _ArchiveUnkeyedContainer(array: indexSet.map { $0 as Any }, codingPath: codingPath)
        }
        guard let array = value as? [Any] else {
            throw CBKeyedArchiveError.typeMismatch(
                expected: "Array",
                actual: String(describing: type(of: value)),
                codingPath: codingPath
            )
        }
        return _ArchiveUnkeyedContainer(array: array, codingPath: codingPath)
    }

    func singleValueContainer() throws -> any SingleValueDecodingContainer {
        _ArchiveSingleValueContainer(value: value, codingPath: codingPath)
    }
}

// MARK: - Keyed Container

struct _ArchiveKeyedContainer<Key: CodingKey>: KeyedDecodingContainerProtocol {
    let dict: [String: Any]
    var codingPath: [any CodingKey]
    var allKeys: [Key] { dict.keys.compactMap { Key(stringValue: $0) } }

    func contains(_ key: Key) -> Bool {
        dict[key.stringValue] != nil
    }

    private func unwrap(_ key: Key) throws -> Any {
        guard let value = dict[key.stringValue] else {
            throw CBKeyedArchiveError.keyNotFound(key.stringValue, codingPath: codingPath)
        }
        return value
    }

    func decodeNil(forKey key: Key) throws -> Bool {
        guard let value = dict[key.stringValue] else { return true }
        return value is NSNull
    }

    func decode(_ type: Bool.Type, forKey key: Key) throws -> Bool {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode(_ type: String.Type, forKey key: Key) throws -> String {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode(_ type: Double.Type, forKey key: Key) throws -> Double {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode(_ type: Float.Type, forKey key: Key) throws -> Float {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode(_ type: Int.Type, forKey key: Key) throws -> Int {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode(_ type: Int8.Type, forKey key: Key) throws -> Int8 {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode(_ type: Int16.Type, forKey key: Key) throws -> Int16 {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode(_ type: Int32.Type, forKey key: Key) throws -> Int32 {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode(_ type: Int64.Type, forKey key: Key) throws -> Int64 {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode(_ type: UInt.Type, forKey key: Key) throws -> UInt {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode(_ type: UInt8.Type, forKey key: Key) throws -> UInt8 {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode(_ type: UInt16.Type, forKey key: Key) throws -> UInt16 {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode(_ type: UInt32.Type, forKey key: Key) throws -> UInt32 {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode(_ type: UInt64.Type, forKey key: Key) throws -> UInt64 {
        try _coerce(try unwrap(key), to: type, codingPath: codingPath + [key])
    }

    func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T {
        try _decodeValue(type, from: try unwrap(key), codingPath: codingPath + [key])
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) throws -> KeyedDecodingContainer<NestedKey> {
        let val = try unwrap(key)
        guard let dict = val as? [String: Any] else {
            throw CBKeyedArchiveError.typeMismatch(
                expected: "Dictionary",
                actual: String(describing: Swift.type(of: val)),
                codingPath: codingPath + [key]
            )
        }
        return KeyedDecodingContainer(_ArchiveKeyedContainer<NestedKey>(dict: dict, codingPath: codingPath + [key]))
    }

    func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer {
        let val = try unwrap(key)
        if let indexSet = val as? IndexSet {
            return _ArchiveUnkeyedContainer(array: indexSet.map { $0 as Any }, codingPath: codingPath + [key])
        }
        guard let array = val as? [Any] else {
            throw CBKeyedArchiveError.typeMismatch(
                expected: "Array",
                actual: String(describing: type(of: val)),
                codingPath: codingPath + [key]
            )
        }
        return _ArchiveUnkeyedContainer(array: array, codingPath: codingPath + [key])
    }

    func superDecoder() throws -> any Decoder {
        let val = dict["super"] ?? dict[""] ?? [String: Any]()
        return _ArchiveDecoder(value: val, codingPath: codingPath)
    }

    func superDecoder(forKey key: Key) throws -> any Decoder {
        let val = try unwrap(key)
        return _ArchiveDecoder(value: val, codingPath: codingPath + [key])
    }
}

// MARK: - Unkeyed Container

struct _ArchiveUnkeyedContainer: UnkeyedDecodingContainer {
    let array: [Any]
    var codingPath: [any CodingKey]
    var count: Int? { array.count }
    var isAtEnd: Bool { currentIndex >= array.count }
    var currentIndex: Int = 0

    private mutating func nextValue() throws -> Any {
        guard !isAtEnd else {
            throw CBKeyedArchiveError.corruptedData("Unkeyed container at end")
        }
        let value = array[currentIndex]
        currentIndex += 1
        return value
    }

    mutating func decodeNil() throws -> Bool {
        guard !isAtEnd else { return false }
        if array[currentIndex] is NSNull {
            currentIndex += 1
            return true
        }
        return false
    }

    mutating func decode(_ type: Bool.Type) throws -> Bool {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode(_ type: String.Type) throws -> String {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode(_ type: Double.Type) throws -> Double {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode(_ type: Float.Type) throws -> Float {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode(_ type: Int.Type) throws -> Int {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode(_ type: Int8.Type) throws -> Int8 {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode(_ type: Int16.Type) throws -> Int16 {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode(_ type: Int32.Type) throws -> Int32 {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode(_ type: Int64.Type) throws -> Int64 {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode(_ type: UInt.Type) throws -> UInt {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode(_ type: UInt8.Type) throws -> UInt8 {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode(_ type: UInt16.Type) throws -> UInt16 {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode(_ type: UInt32.Type) throws -> UInt32 {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode(_ type: UInt64.Type) throws -> UInt64 {
        try _coerce(try nextValue(), to: type, codingPath: codingPath)
    }

    mutating func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try _decodeValue(type, from: try nextValue(), codingPath: codingPath)
    }

    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) throws -> KeyedDecodingContainer<NestedKey> {
        let val = try nextValue()
        guard let dict = val as? [String: Any] else {
            throw CBKeyedArchiveError.typeMismatch(
                expected: "Dictionary",
                actual: String(describing: Swift.type(of: val)),
                codingPath: codingPath
            )
        }
        return KeyedDecodingContainer(_ArchiveKeyedContainer<NestedKey>(dict: dict, codingPath: codingPath))
    }

    mutating func nestedUnkeyedContainer() throws -> any UnkeyedDecodingContainer {
        let val = try nextValue()
        guard let array = val as? [Any] else {
            throw CBKeyedArchiveError.typeMismatch(
                expected: "Array",
                actual: String(describing: type(of: val)),
                codingPath: codingPath
            )
        }
        return _ArchiveUnkeyedContainer(array: array, codingPath: codingPath)
    }

    mutating func superDecoder() throws -> any Decoder {
        let val = try nextValue()
        return _ArchiveDecoder(value: val, codingPath: codingPath)
    }
}

// MARK: - Single Value Container

struct _ArchiveSingleValueContainer: SingleValueDecodingContainer {
    let value: Any
    var codingPath: [any CodingKey]

    func decodeNil() -> Bool {
        value is NSNull
    }

    func decode(_ type: Bool.Type) throws -> Bool {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode(_ type: String.Type) throws -> String {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode(_ type: Double.Type) throws -> Double {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode(_ type: Float.Type) throws -> Float {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode(_ type: Int.Type) throws -> Int {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode(_ type: Int8.Type) throws -> Int8 {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode(_ type: Int16.Type) throws -> Int16 {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode(_ type: Int32.Type) throws -> Int32 {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode(_ type: Int64.Type) throws -> Int64 {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode(_ type: UInt.Type) throws -> UInt {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode(_ type: UInt8.Type) throws -> UInt8 {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode(_ type: UInt16.Type) throws -> UInt16 {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode(_ type: UInt32.Type) throws -> UInt32 {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode(_ type: UInt64.Type) throws -> UInt64 {
        try _coerce(value, to: type, codingPath: codingPath)
    }

    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try _decodeValue(type, from: value, codingPath: codingPath)
    }
}

// MARK: - Coercion Helpers

private func _coerce<T>(_ value: Any, to type: T.Type, codingPath: [any CodingKey]) throws -> T {
    if let v = value as? T {
        return v
    }

    // NSNumber coercion
    if let number = value as? NSNumber {
        switch type {
        case is Bool.Type: return number.boolValue as! T
        case is Int.Type: return number.intValue as! T
        case is Int8.Type: return Int8(number.intValue) as! T
        case is Int16.Type: return Int16(number.intValue) as! T
        case is Int32.Type: return Int32(number.int32Value) as! T
        case is Int64.Type: return number.int64Value as! T
        case is UInt.Type: return UInt(number.uintValue) as! T
        case is UInt8.Type: return UInt8(number.uintValue) as! T
        case is UInt16.Type: return UInt16(number.uintValue) as! T
        case is UInt32.Type: return UInt32(number.uint32Value) as! T
        case is UInt64.Type: return number.uint64Value as! T
        case is Float.Type: return number.floatValue as! T
        case is Double.Type: return number.doubleValue as! T
        case is String.Type: return number.stringValue as! T
        default: break
        }
    }

    // Date → Double coercion (Date.init(from:) decodes timeIntervalSinceReferenceDate)
    if T.self == Double.self, let date = value as? Date {
        return date.timeIntervalSinceReferenceDate as! T
    }

    // Double → Int coercion
    if T.self == Int.self, let d = value as? Double {
        return Int(d) as! T
    }
    if T.self == Double.self, let i = value as? Int {
        return Double(i) as! T
    }
    if T.self == Float.self, let d = value as? Double {
        return Float(d) as! T
    }
    if T.self == Float.self, let i = value as? Int {
        return Float(i) as! T
    }

    throw CBKeyedArchiveError.typeMismatch(
        expected: String(describing: T.self),
        actual: String(describing: Swift.type(of: value)),
        codingPath: codingPath
    )
}
