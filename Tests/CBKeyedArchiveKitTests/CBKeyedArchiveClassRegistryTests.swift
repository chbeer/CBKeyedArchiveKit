import Testing
@testable import CBKeyedArchiveKit

@Suite("CBKeyedArchiveClassRegistry")
struct CBKeyedArchiveClassRegistryTests {

    @Test("Default registry has Foundation types")
    func defaultRegistryHasFoundationTypes() {
        let registry = CBKeyedArchiveClassRegistry.default
        #expect(registry.isRegistered("NSDictionary"))
        #expect(registry.isRegistered("NSMutableDictionary"))
        #expect(registry.isRegistered("NSArray"))
        #expect(registry.isRegistered("NSMutableArray"))
        #expect(registry.isRegistered("NSString"))
        #expect(registry.isRegistered("NSMutableString"))
        #expect(registry.isRegistered("NSData"))
        #expect(registry.isRegistered("NSMutableData"))
        #expect(registry.isRegistered("NSDate"))
        #expect(registry.isRegistered("NSNumber"))
        #expect(registry.isRegistered("NSURL"))
        #expect(registry.isRegistered("NSUUID"))
        #expect(registry.isRegistered("NSNull"))
        #expect(registry.isRegistered("NSSet"))
        #expect(registry.isRegistered("NSMutableSet"))
    }

    @Test("Register custom type")
    func registerCustomType() {
        struct MyType: Codable {}
        let registry = CBKeyedArchiveClassRegistry()
        registry.register(MyType.self, forClassName: "MyCustomClass")
        #expect(registry.isRegistered("MyCustomClass"))
    }

    @Test("Unregistered class is not found")
    func unregisteredClass() {
        let registry = CBKeyedArchiveClassRegistry()
        #expect(!registry.isRegistered("SomeUnknownClass"))
        #expect(registry.registration(forClassName: "SomeUnknownClass") == nil)
    }
}
