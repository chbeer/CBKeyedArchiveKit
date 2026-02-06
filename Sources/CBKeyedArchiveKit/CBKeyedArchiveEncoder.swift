import Foundation

public final class CBKeyedArchiveEncoder: Sendable {
    public let registry: CBKeyedArchiveClassRegistry

    public init(registry: CBKeyedArchiveClassRegistry = .default) {
        self.registry = registry
    }

    public func encode<T: Encodable>(_ value: T) throws -> Data {
        let builder = _ArchiveGraphBuilder()
        // Index 0 is always $null
        _ = builder.addObject(ArchiveKey.null)

        let encoder = _ArchiveEncoderImpl(builder: builder, codingPath: [])
        try value.encode(to: encoder)

        guard let rootUID = encoder.rootUID else {
            throw CBKeyedArchiveError.corruptedData("No root object encoded")
        }

        let archive: [String: Any] = [
            ArchiveKey.archiver: ArchiveKey.archiverValue,
            ArchiveKey.version: ArchiveKey.versionValue,
            ArchiveKey.top: [ArchiveKey.root: UID.createUID(value: rootUID)],
            ArchiveKey.objects: builder.objects,
        ]

        return try PropertyListSerialization.data(fromPropertyList: archive, format: .binary, options: 0)
    }
}

// MARK: - Graph Builder

final class _ArchiveGraphBuilder {
    var objects: [Any] = []

    @discardableResult
    func addObject(_ value: Any) -> Int {
        let index = objects.count
        objects.append(value)
        return index
    }

    func addClassInfo(className: String, classHierarchy: [String]) -> Int {
        let classDict: [String: Any] = [
            ArchiveKey.className: className,
            ArchiveKey.classes: classHierarchy,
        ]
        return addObject(classDict)
    }

    func uidRef(_ index: Int) -> Any {
        UID.createUID(value: index)
    }
}

// MARK: - Encoder Implementation

final class _ArchiveEncoderImpl: Encoder {
    let builder: _ArchiveGraphBuilder
    var codingPath: [any CodingKey]
    var userInfo: [CodingUserInfoKey: Any] { [:] }
    var rootUID: Int?

    init(builder: _ArchiveGraphBuilder, codingPath: [any CodingKey]) {
        self.builder = builder
        self.codingPath = codingPath
    }

    func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        let container = _ArchiveKeyedEncodingContainer<Key>(builder: builder, codingPath: codingPath, encoder: self)
        return KeyedEncodingContainer(container)
    }

    func unkeyedContainer() -> any UnkeyedEncodingContainer {
        _ArchiveUnkeyedEncodingContainer(builder: builder, codingPath: codingPath, encoder: self)
    }

    func singleValueContainer() -> any SingleValueEncodingContainer {
        _ArchiveSingleValueEncodingContainer(builder: builder, codingPath: codingPath, encoder: self)
    }
}

// MARK: - Keyed Encoding Container

final class _ArchiveKeyedEncodingContainer<Key: CodingKey>: KeyedEncodingContainerProtocol {
    let builder: _ArchiveGraphBuilder
    var codingPath: [any CodingKey]
    let encoder: _ArchiveEncoderImpl
    var storage: [String: Any] = [:]
    private var finalized = false

    init(builder: _ArchiveGraphBuilder, codingPath: [any CodingKey], encoder: _ArchiveEncoderImpl) {
        self.builder = builder
        self.codingPath = codingPath
        self.encoder = encoder
    }

    deinit {
        finalizeIfNeeded()
    }

    private func finalizeIfNeeded() {
        guard !finalized else { return }
        finalized = true
        let uid = builder.addObject(storage)
        encoder.rootUID = uid
    }

    func encodeNil(forKey key: Key) throws {
        storage[key.stringValue] = builder.uidRef(0) // $null is at index 0
    }

    func encode(_ value: Bool, forKey key: Key) throws {
        storage[key.stringValue] = value
    }

    func encode(_ value: String, forKey key: Key) throws {
        storage[key.stringValue] = value
    }

    func encode(_ value: Double, forKey key: Key) throws {
        storage[key.stringValue] = value
    }

    func encode(_ value: Float, forKey key: Key) throws {
        storage[key.stringValue] = value
    }

    func encode(_ value: Int, forKey key: Key) throws {
        storage[key.stringValue] = value
    }

    func encode(_ value: Int8, forKey key: Key) throws {
        storage[key.stringValue] = Int(value)
    }

    func encode(_ value: Int16, forKey key: Key) throws {
        storage[key.stringValue] = Int(value)
    }

    func encode(_ value: Int32, forKey key: Key) throws {
        storage[key.stringValue] = Int(value)
    }

    func encode(_ value: Int64, forKey key: Key) throws {
        storage[key.stringValue] = Int(value)
    }

    func encode(_ value: UInt, forKey key: Key) throws {
        storage[key.stringValue] = Int(value)
    }

    func encode(_ value: UInt8, forKey key: Key) throws {
        storage[key.stringValue] = Int(value)
    }

    func encode(_ value: UInt16, forKey key: Key) throws {
        storage[key.stringValue] = Int(value)
    }

    func encode(_ value: UInt32, forKey key: Key) throws {
        storage[key.stringValue] = Int(value)
    }

    func encode(_ value: UInt64, forKey key: Key) throws {
        storage[key.stringValue] = Int(value)
    }

    func encode<T: Encodable>(_ value: T, forKey key: Key) throws {
        let childEncoder = _ArchiveEncoderImpl(builder: builder, codingPath: codingPath + [key])
        try value.encode(to: childEncoder)
        if let uid = childEncoder.rootUID {
            storage[key.stringValue] = builder.uidRef(uid)
        }
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) -> KeyedEncodingContainer<NestedKey> {
        let childEncoder = _ArchiveEncoderImpl(builder: builder, codingPath: codingPath + [key])
        let container = _ArchiveKeyedEncodingContainer<NestedKey>(builder: builder, codingPath: codingPath + [key], encoder: childEncoder)
        // Store UID reference once finalized through deinit
        storage[key.stringValue] = builder.uidRef(builder.objects.count) // placeholder — will be corrected
        return KeyedEncodingContainer(container)
    }

    func nestedUnkeyedContainer(forKey key: Key) -> any UnkeyedEncodingContainer {
        let childEncoder = _ArchiveEncoderImpl(builder: builder, codingPath: codingPath + [key])
        return _ArchiveUnkeyedEncodingContainer(builder: builder, codingPath: codingPath + [key], encoder: childEncoder)
    }

    func superEncoder() -> any Encoder {
        _ArchiveEncoderImpl(builder: builder, codingPath: codingPath)
    }

    func superEncoder(forKey key: Key) -> any Encoder {
        _ArchiveEncoderImpl(builder: builder, codingPath: codingPath + [key])
    }
}

// MARK: - Unkeyed Encoding Container

final class _ArchiveUnkeyedEncodingContainer: UnkeyedEncodingContainer {
    let builder: _ArchiveGraphBuilder
    var codingPath: [any CodingKey]
    let encoder: _ArchiveEncoderImpl
    var count: Int = 0
    var storage: [Any] = []
    private var finalized = false

    init(builder: _ArchiveGraphBuilder, codingPath: [any CodingKey], encoder: _ArchiveEncoderImpl) {
        self.builder = builder
        self.codingPath = codingPath
        self.encoder = encoder
    }

    deinit {
        finalizeIfNeeded()
    }

    private func finalizeIfNeeded() {
        guard !finalized else { return }
        finalized = true
        let uid = builder.addObject(storage)
        encoder.rootUID = uid
    }

    func encodeNil() throws {
        storage.append(builder.uidRef(0))
        count += 1
    }

    func encode(_ value: Bool) throws {
        storage.append(value)
        count += 1
    }

    func encode(_ value: String) throws {
        storage.append(value)
        count += 1
    }

    func encode(_ value: Double) throws {
        storage.append(value)
        count += 1
    }

    func encode(_ value: Float) throws {
        storage.append(value)
        count += 1
    }

    func encode(_ value: Int) throws {
        storage.append(value)
        count += 1
    }

    func encode(_ value: Int8) throws {
        storage.append(Int(value))
        count += 1
    }

    func encode(_ value: Int16) throws {
        storage.append(Int(value))
        count += 1
    }

    func encode(_ value: Int32) throws {
        storage.append(Int(value))
        count += 1
    }

    func encode(_ value: Int64) throws {
        storage.append(Int(value))
        count += 1
    }

    func encode(_ value: UInt) throws {
        storage.append(Int(value))
        count += 1
    }

    func encode(_ value: UInt8) throws {
        storage.append(Int(value))
        count += 1
    }

    func encode(_ value: UInt16) throws {
        storage.append(Int(value))
        count += 1
    }

    func encode(_ value: UInt32) throws {
        storage.append(Int(value))
        count += 1
    }

    func encode(_ value: UInt64) throws {
        storage.append(Int(value))
        count += 1
    }

    func encode<T: Encodable>(_ value: T) throws {
        let childEncoder = _ArchiveEncoderImpl(builder: builder, codingPath: codingPath)
        try value.encode(to: childEncoder)
        if let uid = childEncoder.rootUID {
            storage.append(builder.uidRef(uid))
        }
        count += 1
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) -> KeyedEncodingContainer<NestedKey> {
        let childEncoder = _ArchiveEncoderImpl(builder: builder, codingPath: codingPath)
        let container = _ArchiveKeyedEncodingContainer<NestedKey>(builder: builder, codingPath: codingPath, encoder: childEncoder)
        return KeyedEncodingContainer(container)
    }

    func nestedUnkeyedContainer() -> any UnkeyedEncodingContainer {
        let childEncoder = _ArchiveEncoderImpl(builder: builder, codingPath: codingPath)
        return _ArchiveUnkeyedEncodingContainer(builder: builder, codingPath: codingPath, encoder: childEncoder)
    }

    func superEncoder() -> any Encoder {
        _ArchiveEncoderImpl(builder: builder, codingPath: codingPath)
    }
}

// MARK: - Single Value Encoding Container

final class _ArchiveSingleValueEncodingContainer: SingleValueEncodingContainer {
    let builder: _ArchiveGraphBuilder
    var codingPath: [any CodingKey]
    let encoder: _ArchiveEncoderImpl

    init(builder: _ArchiveGraphBuilder, codingPath: [any CodingKey], encoder: _ArchiveEncoderImpl) {
        self.builder = builder
        self.codingPath = codingPath
        self.encoder = encoder
    }

    func encodeNil() throws {
        encoder.rootUID = 0
    }

    func encode(_ value: Bool) throws {
        encoder.rootUID = builder.addObject(value)
    }

    func encode(_ value: String) throws {
        encoder.rootUID = builder.addObject(value)
    }

    func encode(_ value: Double) throws {
        encoder.rootUID = builder.addObject(value)
    }

    func encode(_ value: Float) throws {
        encoder.rootUID = builder.addObject(value)
    }

    func encode(_ value: Int) throws {
        encoder.rootUID = builder.addObject(value)
    }

    func encode(_ value: Int8) throws {
        encoder.rootUID = builder.addObject(Int(value))
    }

    func encode(_ value: Int16) throws {
        encoder.rootUID = builder.addObject(Int(value))
    }

    func encode(_ value: Int32) throws {
        encoder.rootUID = builder.addObject(Int(value))
    }

    func encode(_ value: Int64) throws {
        encoder.rootUID = builder.addObject(Int(value))
    }

    func encode(_ value: UInt) throws {
        encoder.rootUID = builder.addObject(Int(value))
    }

    func encode(_ value: UInt8) throws {
        encoder.rootUID = builder.addObject(Int(value))
    }

    func encode(_ value: UInt16) throws {
        encoder.rootUID = builder.addObject(Int(value))
    }

    func encode(_ value: UInt32) throws {
        encoder.rootUID = builder.addObject(Int(value))
    }

    func encode(_ value: UInt64) throws {
        encoder.rootUID = builder.addObject(Int(value))
    }

    func encode<T: Encodable>(_ value: T) throws {
        // Handle Foundation types specially
        if let data = value as? Data {
            encoder.rootUID = builder.addObject(data)
            return
        }
        if let date = value as? Date {
            encoder.rootUID = builder.addObject(date)
            return
        }

        let childEncoder = _ArchiveEncoderImpl(builder: builder, codingPath: codingPath)
        try value.encode(to: childEncoder)
        encoder.rootUID = childEncoder.rootUID
    }
}
