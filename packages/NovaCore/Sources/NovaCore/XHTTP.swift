import Foundation

extension SubscriptionParser {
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
