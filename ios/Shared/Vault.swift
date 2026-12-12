import Foundation
import Security
import CryptoKit

enum Vault {
    static let group = "group.io.github.dexsium.novavpn"
    static func folder() throws -> URL {
        guard var url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw CocoaError(.fileNoSuchFile)
        }
        url.appendPathComponent("Private", isDirectory:true)
        try FileManager.default.createDirectory(at:url, withIntermediateDirectories:true)
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try url.setResourceValues(v)
        return url
    }
    static func key() throws -> SymmetricKey {
        // Both targets have a single common default keychain group.
        let query: [String:Any] = [kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:group,kSecAttrAccount as String:"archive.v1"]
        var result: CFTypeRef?
        var read = query
        read[kSecReturnData as String] = true
        let status = SecItemCopyMatching(read as CFDictionary,&result)
        if status == errSecSuccess, let data = result as? Data { return SymmetricKey(data:data) }
        guard status == errSecItemNotFound else { throw CocoaError(.fileReadNoPermission) }
        let key = SymmetricKey(size:.bits256)
        var add = query
        add[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(add as CFDictionary,nil) == errSecSuccess else { throw CocoaError(.fileWriteNoPermission) }
        return key
    }
    static func put(_ data:Data, id:String) throws {
        let box = try AES.GCM.seal(data,using:key(),authenticating:Data(id.utf8))
        guard let bytes = box.combined else { throw CocoaError(.fileWriteUnknown) }
        try bytes.write(to:folder().appendingPathComponent(id),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
    }
    static func read(_ id:String) throws -> Data {
        let data = try Data(contentsOf:folder().appendingPathComponent(id))
        return try AES.GCM.open(.init(combined:data),using:key(),authenticating:Data(id.utf8))
    }
    static func remove(_ id:String) throws {
        try FileManager.default.removeItem(at:folder().appendingPathComponent(id))
    }
}
