import Foundation

extension SubscriptionParser {
    // Limit encrypted subscriptions to the X25519 public key format supported
    // by this client. Never silently fall back to unencrypted VLESS.
    static func checkedEncryption(_ value:String, network:String, security:String) throws -> String {
        if value == "none" { return value }
        let parts = value.split(separator:".",omittingEmptySubsequences:false)
        guard network == "xhttp", security == "tls", parts.count == 4,
              parts[0] == "mlkem768x25519plus", parts[1] == "native",
              parts[2] == "0rtt" || parts[2] == "1rtt",
              parts[3].utf8.count == 43,
              parts[3].utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) ||
                                        (48...57).contains($0) || $0 == 45 || $0 == 95 })
        else { throw ImportError.unsupported }
        let encoded = String(parts[3]).replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/") + "="
        guard let key = Data(base64Encoded:encoded), key.count == 32, key.contains(where: { $0 != 0 }),
              key.base64EncodedString() == encoded else { throw ImportError.invalid }
        return value
    }

    static func checkedXHTTP(_ raw:String, mode:String, encryption:String, security:String) throws -> Map {
        let extra = try xhttpExtra(raw)
        if extra["uplinkDataPlacement"] as? String == "header" {
            guard mode == "packet-up", security == "tls", encryption != "none",
                  extra["uplinkHTTPMethod"] as? String == "GET",
                  extra["scMaxEachPostBytes"] != nil else { throw ImportError.unsupported }
        }
        return extra
    }

    static func xhttpExtra(_ raw:String) throws -> Map {
        guard raw.utf8.count <= 16384 else {throw ImportError.limit}
        try checkDepth(raw)
        guard let object = try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? Map else {throw ImportError.invalid}
        var clean:Map = [:]
        for (key,value) in object {
            switch key {
            case "path":
                // Xray reads path, host and mode from the outer settings.
                guard value is String else {throw ImportError.invalid}
            case "xmux":
                guard let fields = value as? Map else {throw ImportError.invalid}
                var xmux:Map = [:]
                for (field,number) in fields {
                    let text = String(describing:number)
                    let bounds = text.components(separatedBy:"-")
                    guard bounds.count <= 2,bounds.allSatisfy({ $0.count <= 9 && Int($0) != nil }),
                          Int(bounds.first!)! <= Int(bounds.last!)! else {throw ImportError.invalid}
                    switch field {
                    case "cMaxLifetimeMs":
                        guard let ms = Int(text), fields["hMaxReusableSecs"] == nil else {throw ImportError.invalid}
                        xmux["hMaxReusableSecs"] = (ms+999)/1000
                    case "maxConcurrency","maxConnections","cMaxReuseTimes","hMaxRequestTimes","hMaxReusableSecs":
                        xmux[field] = number
                    default:throw ImportError.unsupported
                    }
                }
                clean[key] = xmux
            case "uplinkDataPlacement":
                guard let placement = value as? String, ["body","header"].contains(placement) else { throw ImportError.unsupported }
                clean[key] = placement
            case "scMaxEachPostBytes":
                guard let size = Int(String(describing:value)), (512...4096).contains(size) else { throw ImportError.invalid }
                clean[key] = size
            case "xPaddingObfsMode":
                guard let b = value as? Bool else {throw ImportError.invalid}
                clean[key] = b
            case "sessionKey","seqKey","xPaddingKey","xPaddingHeader","seqPlacement","sessionPlacement",
                 "xPaddingMethod","xPaddingPlacement","uplinkHTTPMethod":
                guard let s = value as? String,s.utf8.count <= 128,
                      s.range(of:"[^A-Za-z0-9_.-]",options:.regularExpression) == nil else {throw ImportError.invalid}
                clean[key] = s
            default:throw ImportError.unsupported
            }
        }
        return clean
    }
}
