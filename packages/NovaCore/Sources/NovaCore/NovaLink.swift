import Foundation
import Network

public enum NovaLink {
    private struct Profile: Codable {
        let Gateway:String
        let Certificate:Data
        let Key:Data
        var Relay:String
        var Username:String
        var Password:String
        var Tag:String?
    }
    private static let prefix = "novalink://"
    private static func unpack(_ link:String) throws -> Profile {
        guard link.hasPrefix(prefix), link.utf8.count < 12288 else {throw ImportError.invalid}
        var blob = link.dropFirst(prefix.count).replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/")
        blob += String(repeating:"=",count:(4-blob.utf8.count%4)%4)
        guard let data = Data(base64Encoded:blob),let p = try? JSONDecoder().decode(Profile.self,from:data),
              p.Key.count == 32,(128...4096).contains(p.Certificate.count),p.Certificate.first == 0x30,
              let (ip,_) = address(p.Gateway),IPv4Address(ip) != nil else {throw ImportError.invalid}
        return p
    }
    private static func address(_ value:String) -> (String,Int)? {
        let parts = value.split(separator:":",omittingEmptySubsequences:false)
        guard parts.count == 2,let port = UInt16(parts[1]),port>0, String(port)==String(parts[1]),
              !parts[0].isEmpty,parts[0].count<=253,parts[0].utf8.allSatisfy({
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0==45 || $0==46
              }) else {return nil}
        return (String(parts[0]),Int(port))
    }
    private static func verify(_ p:Profile) throws -> (String,Int) {
        guard let endpoint = address(p.Relay), (1...512).contains(p.Username.utf8.count),
              (1...512).contains(p.Password.utf8.count) else {throw ImportError.invalid}
        return endpoint
    }
    public static func enroll(_ gateway:String,relay:String,user:String,password:String) throws -> String {
        var p = try unpack(gateway.trimmingCharacters(in:.whitespacesAndNewlines))
        p.Relay = relay.trimmingCharacters(in:.whitespacesAndNewlines)
        p.Username = user
        p.Password = password
        p.Tag = nil
        _ = try verify(p)
        let data = try JSONEncoder().encode(p)
        return prefix + data.base64EncodedString().replacingOccurrences(of:"+",with:"-")
            .replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
    }
    static func parse(_ link:String) throws -> (Endpoint,String) {
        let p = try unpack(link)
        let (host,port) = try verify(p)
        let node = Endpoint(name:"Nova Link · "+host,host:host,kind:"novalink",transport:"TURN / QUIC",
                            security:"TLS 1.3",port:port,options:[:],authRef:UUID(),restriction:nil)
        return (node,link)
    }
    static func configuration(_ node:Endpoint,secret:String) throws -> Data {
        var p = try unpack(secret)
        let (host,port) = try verify(p)
        guard node.host == host,node.port == port else {throw ImportError.invalid}
        p.Tag = node.outboundTag
        return try JSONEncoder().encode(["NovaLink":p])
    }
}
public extension Endpoint {
    var isNovaLink:Bool {kind=="novalink"}
}
