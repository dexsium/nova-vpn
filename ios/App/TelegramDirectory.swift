import Foundation
import NovaCore

enum TelegramDirectory {
    // This key verifies a public document. There is no signing secret in Nova.
    private static let verificationKey = Data(base64Encoded: "YyHq1vZxmM+eV5cGEyqaBREK10FIoUlm3c2oYZqv3CA=")!
    private static let cacheID = "telegram.server.v1"
    static var address: URL? {
        guard let names = Bundle.main.object(forInfoDictionaryKey:"NovaTelegramCDN") as? String,
              let name = names.split(separator:"|").last else { return nil }
        return URL(string:"https://\(name)/nova-telegram/v1/server.json")
    }

    static func cached() -> TelegramServer? {
        guard let data = try? Vault.read(cacheID, scope:.local) else { return nil }
        return try? TelegramServer.verified(data, publicKey:verificationKey)
    }

    static func fetch(from url: URL, previous: TelegramServer?) async throws -> (TelegramServer, Data) {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 10
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        let request = URLRequest(url:url, cachePolicy:.reloadIgnoringLocalCacheData, timeoutInterval:8)
        let (bytes,response) = try await session.bytes(for:request, delegate:NoRedirect())
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url,
              http.expectedContentLength <= 4096 else { throw ImportError.invalid }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 4096 else { throw ImportError.invalid }
            data.append(byte)
        }
        return (try TelegramServer.verified(data, publicKey:verificationKey, previous:previous), data)
    }

    static func cache(_ data: Data) throws {
        try Vault.put(data, id:cacheID, scope:.local)
    }
}
