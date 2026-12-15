# CBKeyedArchiveKit

Read and write `NSKeyedArchiver` archives with Swift `Codable` — without `NSKeyedArchiver`,
`NSKeyedUnarchiver` or the Objective-C runtime.

CBKeyedArchiveKit parses the keyed-archive property list format itself (`$archiver`, `$top`,
`$objects`, `CF$UID` references, `$class` metadata) and maps it onto `Decodable` / `Encodable`
types. That makes it useful for:

- reading archives written by legacy Objective-C apps (documents, preferences, caches) into
  plain Swift structs,
- writing archives that existing Objective-C code can still open with `NSKeyedUnarchiver`,
- doing either on platforms without Objective-C, such as Linux and Android.

## Requirements

- Swift 6.1+
- iOS 15+, macOS 11+, Linux, Android
- No dependencies besides Foundation

## Installation

Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/chbeer/CBKeyedArchiveKit.git", branch: "main"),
],
targets: [
    .target(name: "MyTarget", dependencies: ["CBKeyedArchiveKit"]),
]
```

## Decoding

```swift
import CBKeyedArchiveKit

let data = try Data(contentsOf: archiveURL)
let decoder = CBKeyedArchiveDecoder()

// Foundation collections decode directly
let settings = try decoder.decode([String: CBArchiveValue].self, from: data)
```

### Custom Objective-C classes

Every `$class` in an archive must be known to the decoder's registry. Foundation classes are
registered by default; register your own classes with the `Codable` type that should receive
their fields. The keys of the type's `CodingKeys` are the keys the Objective-C class used in
`-encodeWithCoder:`.

```swift
struct Person: Codable {
    var name: String
    var age: Int
    var tags: [String]

    enum CodingKeys: String, CodingKey {
        case name = "Name", age = "Age", tags = "Tags"
    }
}

let registry = CBKeyedArchiveClassRegistry.withFoundationTypes()
registry.register(Person.self, forClassName: "Person")

let decoder = CBKeyedArchiveDecoder(registry: registry)
let person = try decoder.decode(Person.self, from: data)
```

Classes that aren't registered make decoding fail with `CBKeyedArchiveError.unknownClass`.

> `CBKeyedArchiveClassRegistry.default` is shared. Registering into it affects every user of
> `.default`, so prefer an own registry from `withFoundationTypes()`.

### Supported Foundation classes

| Archived class | Decoded as |
| --- | --- |
| `NSDictionary`, `NSMutableDictionary` | `[String: Any]` (keyed container) |
| `NSArray`, `NSMutableArray` | `[Any]` (unkeyed container) |
| `NSSet`, `NSMutableSet`, `NSOrderedSet`, `NSMutableOrderedSet` | `[Any]` (unkeyed container) |
| `NSString`, `NSMutableString` | `String` |
| `NSData`, `NSMutableData` | `Data` |
| `NSDate` | `Date` |
| `NSNumber`, `NSDecimalNumber` | `Bool`, `Int` or `Double` |
| `NSURL` | `String` or `URL` |
| `NSUUID` | `String` or `UUID` |
| `NSIndexSet`, `NSMutableIndexSet` | `IndexSet` |
| `NSNull` | `nil` |

## Encoding

```swift
let encoder = CBKeyedArchiveEncoder()          // binary plist by default
let data = try encoder.encode(["a": [1, 2], "b": []])

let xmlEncoder = CBKeyedArchiveEncoder(outputFormat: .xml)
```

The encoder maps Swift values to Foundation classes:

| Swift value | Archived as |
| --- | --- |
| type conforming to `CBKeyedArchiveClass` | object with `$class` |
| other keyed containers (structs, `[String: T]`) | `NSDictionary` |
| unkeyed containers (arrays) | `NSArray` |
| `String` | `NSString` |
| `Data` | `NSData` |
| `Date` | `NSDate` |
| `IndexSet` | `NSIndexSet` |
| `CBArchiveValue` | the exact Foundation type it represents |

### Writing Objective-C objects

To write an object that `NSKeyedUnarchiver` instantiates as a specific class, conform to
`CBKeyedArchiveClass` and return the class hierarchy, starting with the class itself.
`NSObject` is appended automatically if it's missing.

```swift
struct Person: Codable, CBKeyedArchiveClass {
    var archiveClassHierarchy: [String] { ["Person"] }

    var name: String
    var age: Int
    var active: Bool

    enum CodingKeys: String, CodingKey {
        case name = "Name", age = "Age", active = "Active"
    }
}

let data = try CBKeyedArchiveEncoder().encode(person)
```

Inside such an object, `Bool`, integer and floating point properties are stored inline, like
`-encodeInt:forKey:` / `-encodeBool:forKey:`, so the Objective-C side reads them with
`-decodeIntForKey:` etc. Everything else is stored as an object reference, like
`-encodeObject:forKey:`. To store a number as an `NSNumber` object instead, wrap it in
`CBArchiveValue`.

## `CBArchiveValue`

`CBArchiveValue` is a type-preserving property list value for heterogeneous data such as
preferences dictionaries:

```swift
public enum CBArchiveValue {
    case null, bool(Bool), int(Int), double(Double), string(String), data(Data)
    case date(Date), indexSet(IndexSet)
    case array([CBArchiveValue]), dictionary([String: CBArchiveValue])
}
```

When decoded, it keeps the exact archived type: an `NSNumber` boolean, integer and real stay
distinguishable, and an `NSIndexSet` stays an index set. When encoded, it writes the same
Foundation type again, so values round-trip unchanged.

Lenient accessors convert between related types, similar to Foundation's `-boolValue` /
`-intValue`: `boolValue`, `intValue`, `doubleValue`, `stringValue`, `dataValue`, `dateValue`,
`arrayValue`, `dictionaryValue` and `indexSetValue`.

```swift
let prefs = try decoder.decode([String: CBArchiveValue].self, from: data)
let fontSize = prefs["FontSize"]?.doubleValue ?? 12
let showToolbar = prefs["ShowToolbar"]?.boolValue ?? true
```

## Errors

Decoding and encoding throw `CBKeyedArchiveError`:

- `invalidArchive` – the data isn't a keyed archive
- `unknownClass(String)` – a `$class` isn't registered
- `typeMismatch(expected:actual:codingPath:)`
- `keyNotFound(_:codingPath:)`
- `corruptedData(String)`

## Platform notes

On Apple platforms, `NSNumber` types are told apart with CoreFoundation. On Linux and Android
(for example with [Skip](https://skip.tools)) the package uses the Swift value types and
`NSNumber`'s Objective-C type code instead, so booleans, integers and reals keep their type there
too. The tests that compare output with `NSKeyedArchiver` / `NSKeyedUnarchiver` run only where
Objective-C is available.

## Tests

```sh
swift test
```

## License

MIT — see [LICENSE](LICENSE).
