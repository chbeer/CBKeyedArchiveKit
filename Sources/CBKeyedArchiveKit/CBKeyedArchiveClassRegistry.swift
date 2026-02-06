import Foundation

public final class CBKeyedArchiveClassRegistry: @unchecked Sendable {
    typealias FoundationConverter = @Sendable ([String: Any], ObjectGraphResolver) throws -> Any

    struct Registration {
        let codableType: (any Codable.Type)?
        let foundationConverter: FoundationConverter?
    }

    private var registrations: [String: Registration] = [:]

    public init() {}

    public func register<T: Codable>(_ type: T.Type, forClassName name: String) {
        registrations[name] = Registration(codableType: type, foundationConverter: nil)
    }

    func registerFoundation(_ name: String, converter: @escaping FoundationConverter) {
        registrations[name] = Registration(codableType: nil, foundationConverter: converter)
    }

    func registration(forClassName name: String) -> Registration? {
        registrations[name]
    }

    func isRegistered(_ name: String) -> Bool {
        registrations[name] != nil
    }

    public static let `default`: CBKeyedArchiveClassRegistry = {
        let registry = CBKeyedArchiveClassRegistry()
        registerFoundationTypes(in: registry)
        return registry
    }()

    private static func registerFoundationTypes(in registry: CBKeyedArchiveClassRegistry) {
        // NSDictionary / NSMutableDictionary
        let dictConverter: FoundationConverter = { dict, resolver in
            guard let keyUIDs = dict[ArchiveKey.nsKeys] as? [Any],
                  let valueUIDs = dict[ArchiveKey.nsObjects] as? [Any] else {
                throw CBKeyedArchiveError.corruptedData("NSDictionary missing NS.keys or NS.objects")
            }
            let keys = try keyUIDs.map { try resolver.resolveValue($0) }
            let values = try valueUIDs.map { try resolver.resolveValue($0) }
            guard keys.count == values.count else {
                throw CBKeyedArchiveError.corruptedData("NSDictionary key/value count mismatch")
            }
            var result: [String: Any] = [:]
            for (key, value) in zip(keys, values) {
                guard let stringKey = key as? String else {
                    throw CBKeyedArchiveError.corruptedData("NSDictionary key is not a string")
                }
                result[stringKey] = value
            }
            return result
        }
        registry.registerFoundation("NSDictionary", converter: dictConverter)
        registry.registerFoundation("NSMutableDictionary", converter: dictConverter)

        // NSArray / NSMutableArray
        let arrayConverter: FoundationConverter = { dict, resolver in
            guard let objectUIDs = dict[ArchiveKey.nsObjects] as? [Any] else {
                throw CBKeyedArchiveError.corruptedData("NSArray missing NS.objects")
            }
            return try objectUIDs.map { try resolver.resolveValue($0) }
        }
        registry.registerFoundation("NSArray", converter: arrayConverter)
        registry.registerFoundation("NSMutableArray", converter: arrayConverter)

        // NSString / NSMutableString
        let stringConverter: FoundationConverter = { dict, _ in
            guard let string = dict[ArchiveKey.nsString] as? String else {
                throw CBKeyedArchiveError.corruptedData("NSString missing NS.string")
            }
            return string
        }
        registry.registerFoundation("NSString", converter: stringConverter)
        registry.registerFoundation("NSMutableString", converter: stringConverter)

        // NSData / NSMutableData
        let dataConverter: FoundationConverter = { dict, _ in
            guard let data = dict[ArchiveKey.nsData] as? Data else {
                throw CBKeyedArchiveError.corruptedData("NSData missing NS.data")
            }
            return data
        }
        registry.registerFoundation("NSData", converter: dataConverter)
        registry.registerFoundation("NSMutableData", converter: dataConverter)

        // NSDate
        registry.registerFoundation("NSDate") { dict, _ in
            guard let time = dict[ArchiveKey.nsTime] as? Double else {
                throw CBKeyedArchiveError.corruptedData("NSDate missing NS.time")
            }
            return Date(timeIntervalSinceReferenceDate: time)
        }

        // NSNumber / NSDecimalNumber / __NSCFBoolean / __NSCFNumber
        let numberConverter: FoundationConverter = { dict, _ in
            if let boolVal = dict[ArchiveKey.nsBoolVal] {
                return boolVal
            }
            if let intVal = dict[ArchiveKey.nsIntVal] {
                return intVal
            }
            if let dblVal = dict[ArchiveKey.nsDoubleVal] {
                return dblVal
            }
            throw CBKeyedArchiveError.corruptedData("NSNumber missing value key")
        }
        registry.registerFoundation("NSNumber", converter: numberConverter)
        registry.registerFoundation("NSDecimalNumber", converter: numberConverter)
        registry.registerFoundation("__NSCFBoolean", converter: numberConverter)
        registry.registerFoundation("__NSCFNumber", converter: numberConverter)

        // NSSet / NSMutableSet
        let setConverter: FoundationConverter = { dict, resolver in
            guard let objectUIDs = dict[ArchiveKey.nsObjects] as? [Any] else {
                throw CBKeyedArchiveError.corruptedData("NSSet missing NS.objects")
            }
            return try objectUIDs.map { try resolver.resolveValue($0) }
        }
        registry.registerFoundation("NSSet", converter: setConverter)
        registry.registerFoundation("NSMutableSet", converter: setConverter)
        registry.registerFoundation("NSOrderedSet", converter: setConverter)
        registry.registerFoundation("NSMutableOrderedSet", converter: setConverter)

        // NSURL
        registry.registerFoundation("NSURL") { dict, resolver in
            let base = dict[ArchiveKey.nsBase].flatMap { val -> String? in
                if let resolved = try? resolver.resolveValue(val) {
                    return resolved as? String
                }
                return val as? String
            }
            guard let relative = dict[ArchiveKey.nsRelative] else {
                throw CBKeyedArchiveError.corruptedData("NSURL missing NS.relative")
            }
            let resolvedRelative = try resolver.resolveValue(relative)
            guard let relString = resolvedRelative as? String else {
                throw CBKeyedArchiveError.corruptedData("NSURL NS.relative is not a string")
            }
            if let base = base, !base.isEmpty {
                return base + relString
            }
            return relString
        }

        // NSUUID
        registry.registerFoundation("NSUUID") { dict, _ in
            guard let bytes = dict[ArchiveKey.nsUUIDBytes] as? Data, bytes.count == 16 else {
                throw CBKeyedArchiveError.corruptedData("NSUUID missing or invalid NS.uuidbytes")
            }
            let uuid = bytes.withUnsafeBytes { buf -> uuid_t in
                buf.load(as: uuid_t.self)
            }
            return UUID(uuid: uuid).uuidString
        }

        // NSIndexSet / NSMutableIndexSet
        registry.registerFoundation("NSIndexSet") { dict, _ in
            guard let count = dict["NSRangeCount"] as? Int else {
                return [Int]()
            }
            if count <= 0 {
                return [Int]()
            }
            if let location = dict["NSLocation"] as? Int,
               let length = dict["NSLength"] as? Int,
               length > 0 {
                return Array(location..<(location + length))
            }
            return [Int]()
        }
        registry.registerFoundation("NSMutableIndexSet") { dict, _ in
            guard let count = dict["NSRangeCount"] as? Int else {
                return [Int]()
            }
            if count <= 0 {
                return [Int]()
            }
            if let location = dict["NSLocation"] as? Int,
               let length = dict["NSLength"] as? Int,
               length > 0 {
                return Array(location..<(location + length))
            }
            return [Int]()
        }

        // NSNull
        registry.registerFoundation("NSNull") { _, _ in
            NSNull()
        }
    }
}
