public enum CBKeyedArchiveError: Error, Sendable {
    case invalidArchive
    case unknownClass(String)
    case typeMismatch(expected: String, actual: String, codingPath: [any CodingKey])
    case keyNotFound(String, codingPath: [any CodingKey])
    case corruptedData(String)
}
