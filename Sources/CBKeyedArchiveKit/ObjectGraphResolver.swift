import Foundation

final class ObjectGraphResolver {
    private let objects: [Any]
    private let registry: CBKeyedArchiveClassRegistry
    private var resolved: [Int: Any] = [:]
    private var inProgress: Set<Int> = []

    init(rawArchive: [String: Any], registry: CBKeyedArchiveClassRegistry) throws {
        guard let archiver = rawArchive[ArchiveKey.archiver] as? String,
              archiver == ArchiveKey.archiverValue else {
            throw CBKeyedArchiveError.invalidArchive
        }
        guard let version = rawArchive[ArchiveKey.version] as? Int,
              version == ArchiveKey.versionValue else {
            throw CBKeyedArchiveError.invalidArchive
        }
        guard let objects = rawArchive[ArchiveKey.objects] as? [Any] else {
            throw CBKeyedArchiveError.invalidArchive
        }
        self.objects = objects
        self.registry = registry
    }

    func resolve(top: [String: Any]) throws -> Any {
        guard let rootRef = top[ArchiveKey.root] else {
            throw CBKeyedArchiveError.invalidArchive
        }
        return try resolveValue(rootRef)
    }

    func resolveValue(_ value: Any) throws -> Any {
        if let uid = UID.value(from: value) {
            return try resolveObject(at: uid)
        }
        if let dict = value as? [String: Any], let cfuid = dict["CF$UID"] as? Int {
            return try resolveObject(at: cfuid)
        }
        return value
    }

    private func resolveObject(at index: Int) throws -> Any {
        if let cached = resolved[index] {
            return cached
        }

        guard index >= 0, index < objects.count else {
            throw CBKeyedArchiveError.corruptedData("UID index \(index) out of range")
        }

        if inProgress.contains(index) {
            let result = NSNull()
            resolved[index] = result
            return result
        }

        let raw = objects[index]

        // $null sentinel
        if let str = raw as? String, str == ArchiveKey.null {
            let result = NSNull()
            resolved[index] = result
            return result
        }

        // Primitives pass through
        if raw is String || raw is Int || raw is Double || raw is Float || raw is Bool || raw is Data || raw is Date {
            resolved[index] = raw
            return raw
        }
        if raw is NSNumber {
            resolved[index] = raw
            return raw
        }

        // Dictionary with possible $class
        if let dict = raw as? [String: Any] {
            inProgress.insert(index)
            defer { inProgress.remove(index) }

            if let classRef = dict[ArchiveKey.classKey] {
                let classInfo = try resolveClassInfo(classRef)
                let className = classInfo.name

                if let registration = registry.registration(forClassName: className) {
                    if let converter = registration.foundationConverter {
                        let result = try converter(dict, self)
                        resolved[index] = result
                        return result
                    } else {
                        // User-registered Codable type: resolve all UID values, strip $class
                        let resolvedDict = try resolveAllValues(in: dict, strippingClass: true)
                        resolved[index] = resolvedDict
                        return resolvedDict
                    }
                } else {
                    throw CBKeyedArchiveError.unknownClass(className)
                }
            } else {
                // Plain dict without $class — resolve all values
                let resolvedDict = try resolveAllValues(in: dict, strippingClass: false)
                resolved[index] = resolvedDict
                return resolvedDict
            }
        }

        // Array
        if let array = raw as? [Any] {
            inProgress.insert(index)
            defer { inProgress.remove(index) }
            let result = try array.map { try resolveValue($0) }
            resolved[index] = result
            return result
        }

        // Unknown type — return as-is
        resolved[index] = raw
        return raw
    }

    private struct ClassInfo {
        let name: String
        let hierarchy: [String]
    }

    private func resolveClassInfo(_ classRef: Any) throws -> ClassInfo {
        let classDict: [String: Any]
        if let uid = UID.value(from: classRef) {
            guard uid >= 0, uid < objects.count else {
                throw CBKeyedArchiveError.corruptedData("Class UID out of range")
            }
            guard let dict = objects[uid] as? [String: Any] else {
                throw CBKeyedArchiveError.corruptedData("Class object is not a dictionary")
            }
            classDict = dict
        } else if let dict = classRef as? [String: Any] {
            if let cfuid = dict["CF$UID"] as? Int {
                guard cfuid >= 0, cfuid < objects.count else {
                    throw CBKeyedArchiveError.corruptedData("Class UID out of range")
                }
                guard let resolved = objects[cfuid] as? [String: Any] else {
                    throw CBKeyedArchiveError.corruptedData("Class object is not a dictionary")
                }
                classDict = resolved
            } else {
                classDict = dict
            }
        } else {
            throw CBKeyedArchiveError.corruptedData("Invalid class reference")
        }

        guard let name = classDict[ArchiveKey.className] as? String else {
            throw CBKeyedArchiveError.corruptedData("Class info missing \(ArchiveKey.className)")
        }
        let hierarchy = classDict[ArchiveKey.classes] as? [String] ?? [name]
        return ClassInfo(name: name, hierarchy: hierarchy)
    }

    private func resolveAllValues(in dict: [String: Any], strippingClass: Bool) throws -> [String: Any] {
        var result: [String: Any] = [:]
        for (key, value) in dict {
            if strippingClass && key == ArchiveKey.classKey { continue }
            result[key] = try resolveValue(value)
        }
        return result
    }
}
