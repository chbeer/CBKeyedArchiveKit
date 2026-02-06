import Foundation

enum UID {
    static func value(from object: Any) -> Int? {
        guard isUID(object) else { return nil }

        // Parse from description like "<CFKeyedArchiverUID ...>{value = 1}"
        let desc = String(describing: object)
        if let range = desc.range(of: "value = ") {
            let after = desc[range.upperBound...]
            if let endBrace = after.firstIndex(of: "}") {
                let numStr = after[..<endBrace].trimmingCharacters(in: .whitespaces)
                if let parsed = Int(numStr) {
                    return parsed
                }
            }
        }

        // Try Mirror
        let mirror = Mirror(reflecting: object)
        for child in mirror.children {
            if let intVal = child.value as? Int { return intVal }
            if let uintVal = child.value as? UInt { return Int(uintVal) }
            if let uint32Val = child.value as? UInt32 { return Int(uint32Val) }
        }

        return nil
    }

    static func isUID(_ object: Any) -> Bool {
        let desc = String(describing: object)
        if desc.contains("CFKeyedArchiverUID") { return true }
        let typeName = String(describing: type(of: object))
        return typeName.contains("CFUID") || typeName.contains("NSKeyedArchiverUID")
    }

    static func createUID(value: Int) -> Any {
        let dict: NSDictionary = ["CF$UID": value]
        return dict
    }
}
