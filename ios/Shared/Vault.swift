import Foundation
import Security
import CryptoKit

enum Vault {
    static let group = "group.io.github.dexsium.novavpn"
    enum Scope { case shared, local }
    enum Failure: Error {
        case missingGroup
        case keychain(OSStatus)
    }

    static func folder(_ scope:Scope = .shared) throws -> URL {
        var url:URL
        switch scope {
        case .shared:
            guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:group) else {
                throw Failure.missingGroup
            }
            url = container
        case .local:
            url = try FileManager.default.url(for:.applicationSupportDirectory, in:.userDomainMask,
                                              appropriateFor:nil, create:true)
        }
        url.appendPathComponent("Private", isDirectory:true)
        try FileManager.default.createDirectory(at:url, withIntermediateDirectories:true)
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try url.setResourceValues(v)
        return url
    }
    static func telegramSeed() throws -> Data {
        try key(.local, create:true, accountName:"telegram.device.v1").withUnsafeBytes { Data($0) }
    }
    private static func key(_ scope:Scope, create:Bool, accountName:String? = nil) throws -> SymmetricKey {
        // A missing decryption key must never be replaced while opening an existing archive.
        let account = accountName ?? (scope == .shared ? "archive.v1" : "local.library.v1")
        let query: [String:Any] = [kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:group,kSecAttrAccount as String:account]
        var result: CFTypeRef?
        var read = query
        read[kSecReturnData as String] = true
        let status = SecItemCopyMatching(read as CFDictionary,&result)
        if status == errSecSuccess, let data = result as? Data { return SymmetricKey(data:data) }
        guard create, status == errSecItemNotFound else { throw Failure.keychain(status) }
        let key = SymmetricKey(size:.bits256)
        var add = query
        add[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let added = SecItemAdd(add as CFDictionary,nil)
        if added == errSecDuplicateItem { return try self.key(scope,create:false,accountName:accountName) }
        guard added == errSecSuccess else { throw Failure.keychain(added) }
        return key
    }
    static func put(_ data:Data, id:String, scope:Scope = .shared) throws {
        let file = try folder(scope).appendingPathComponent(id)
        let box = try AES.GCM.seal(data,using:key(scope,create:true),authenticating:Data(id.utf8))
        guard let bytes = box.combined else { throw CocoaError(.fileWriteUnknown) }
        try bytes.write(to:file,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
    }
    static func read(_ id:String, scope:Scope = .shared) throws -> Data {
        let data = try Data(contentsOf:folder(scope).appendingPathComponent(id))
        return try AES.GCM.open(.init(combined:data),using:key(scope,create:false),authenticating:Data(id.utf8))
    }
    static func remove(_ id:String) throws {
        try FileManager.default.removeItem(at:folder().appendingPathComponent(id))
    }
}
