import Foundation

/// A type-preserving property list value.
///
/// When decoded with ``CBKeyedArchiveDecoder`` the exact archived type is kept
/// (`NSNumber` booleans, integers and reals stay distinguishable, `NSIndexSet` stays an index set).
/// When encoded with ``CBKeyedArchiveEncoder`` the same Foundation type is written again, so
/// values round-trip unchanged. Use it for heterogeneous dictionaries such as preferences.
public enum CBArchiveValue: Codable, Equatable, Hashable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case data(Data)
    case date(Date)
    case indexSet(IndexSet)
    case array([CBArchiveValue])
    case dictionary([String: CBArchiveValue])

    // MARK: Raw conversion

    /// Creates a value from a resolved archive / property list object.
    public init(raw: Any) {
        switch raw {
        case is NSNull:
            self = .null
        case let value as String:
            self = .string(value)
        case let value as Data:
            self = .data(value)
        case let value as Date:
            self = .date(value)
        case let value as IndexSet:
            self = .indexSet(value)
#if canImport(Darwin)
        case let value as NSNumber:
            if CFGetTypeID(value) == CFBooleanGetTypeID() {
                self = .bool(value.boolValue)
            } else if CFNumberIsFloatType(value) {
                self = .double(value.doubleValue)
            } else {
                self = .int(value.intValue)
            }
#else
        // No CoreFoundation type checks outside Apple platforms (Linux, Android):
        // numbers arrive as Swift values or as NSNumber with an Objective-C type code.
        // PropertyListSerialization returns booleans as `Bool` and other numbers as `NSNumber`.
        // Compare the exact types: `as? Bool` also succeeds for an NSNumber 0 or 1, and
        // `as? Int` for a real without fraction.
        case let value as Bool where type(of: raw) == Bool.self:
            self = .bool(value)
        case let value as Int where type(of: raw) == Int.self:
            self = .int(value)
        case let value as Double where type(of: raw) == Double.self:
            self = .double(value)
        case let value as NSNumber:
            switch String(cString: value.objCType) {
            case "B": self = .bool(value.boolValue)
            case "f", "d": self = .double(value.doubleValue)
            default: self = .int(value.intValue)
            }
#endif
        case let value as [Any]:
            self = .array(value.map { CBArchiveValue(raw: $0) })
        case let value as [String: Any]:
            self = .dictionary(value.mapValues { CBArchiveValue(raw: $0) })
        default:
            self = .string(String(describing: raw))
        }
    }

    // MARK: Codable

    public init(from decoder: Decoder) throws {
        if let archiveDecoder = decoder as? _ArchiveDecoder {
            self.init(raw: archiveDecoder.value)
            return
        }
        if let container = try? decoder.singleValueContainer() {
            if container.decodeNil() {
                self = .null
                return
            }
            if let value = try? container.decode(Bool.self) { self = .bool(value); return }
            if let value = try? container.decode(Int.self) { self = .int(value); return }
            if let value = try? container.decode(Double.self) { self = .double(value); return }
            if let value = try? container.decode(String.self) { self = .string(value); return }
            if let value = try? container.decode(Date.self) { self = .date(value); return }
            if let value = try? container.decode(Data.self) { self = .data(value); return }
            if let value = try? container.decode([String: CBArchiveValue].self) { self = .dictionary(value); return }
            if let value = try? container.decode([CBArchiveValue].self) { self = .array(value); return }
        }
        throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                debugDescription: "Unsupported CBArchiveValue"))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .data(let value): try container.encode(value)
        case .date(let value): try container.encode(value)
        case .indexSet(let value): try container.encode(Array(value))
        case .array(let value): try container.encode(value)
        case .dictionary(let value): try container.encode(value)
        }
    }

    // MARK: Accessors (lenient, like Foundation's -boolValue / -intValue)

    public var boolValue: Bool? {
        switch self {
        case .bool(let value): return value
        case .int(let value): return value != 0
        case .double(let value): return value != 0
        case .string(let value):
            switch value.lowercased() {
            case "1", "true", "yes", "y": return true
            case "0", "false", "no", "n", "": return false
            default: return (Int(value) ?? 0) != 0
            }
        default: return nil
        }
    }

    public var intValue: Int? {
        switch self {
        case .bool(let value): return value ? 1 : 0
        case .int(let value): return value
        case .double(let value): return Int(value)
        case .string(let value): return Int(value) ?? Double(value).map { Int($0) }
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .bool(let value): return value ? 1 : 0
        case .int(let value): return Double(value)
        case .double(let value): return value
        case .string(let value): return Double(value)
        default: return nil
        }
    }

    public var stringValue: String? {
        switch self {
        case .string(let value): return value
        case .int(let value): return String(value)
        case .double(let value): return String(value)
        case .bool(let value): return value ? "1" : "0"
        default: return nil
        }
    }

    public var dataValue: Data? {
        if case .data(let value) = self { return value }
        return nil
    }

    public var dateValue: Date? {
        if case .date(let value) = self { return value }
        return nil
    }

    public var arrayValue: [CBArchiveValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    public var dictionaryValue: [String: CBArchiveValue]? {
        if case .dictionary(let value) = self { return value }
        return nil
    }

    /// Index set, or an array of integers interpreted as indexes.
    public var indexSetValue: IndexSet? {
        switch self {
        case .indexSet(let value): return value
        case .array(let values): return IndexSet(values.compactMap { $0.intValue }.filter { $0 >= 0 })
        case .string(let value):
            let numbers = value.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            return IndexSet(numbers)
        default: return nil
        }
    }
}
