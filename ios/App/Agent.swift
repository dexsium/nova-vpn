import Foundation
import NovaCore
import Control
import NetworkExtension

struct Pairing:Decodable {
    let origin:URL
    let secret:String
    let certificate:Data?
    let name:String?
}
struct Agent:Codable {
    let origin:URL
    var token:String
    var certificate:Data?
    var name:String?
    var journal:JournalAgent { JournalAgent(origin:origin,certificate:certificate,name:name) }
    var title:String { (name.map {String($0.prefix(42))+" · "} ?? "")+(origin.host ?? "") }
    func payload(_ path:String,verb:String = "POST",body:[String:String]) throws -> Data {
        guard let certificate,let ip = origin.host,origin.port == 17892 else {throw ImportError.invalid}
        let fields:[String:Any] = ["IP":ip,"Certificate":certificate.base64EncodedString(),"Token":token,"Path":path,"Verb":verb,"Body":body]
        return try JSONSerialization.data(withJSONObject:fields)
    }
    func certified(_ path:String,verb:String = "POST",body:[String:String],tunnel:NETunnelProviderSession? = nil) async throws -> AgentReply {
        let data = try payload(path,verb:verb,body:body)
        let response:Data?
        if let tunnel {
            response = try await withCheckedThrowingContinuation { (continuation:CheckedContinuation<Data?,Error>) in
                do {
                    try tunnel.sendProviderMessage(Data([2])+data) {value in continuation.resume(returning:value)}
                } catch {continuation.resume(throwing:error)}
            }
        } else {
            response = await Task.detached {ControlRequest(data)}.value
        }
        guard let response else {throw ImportError.invalid}
        return try JSONDecoder().decode(AgentReply.self,from:response)
    }
    func call(_ path:String,verb:String = "POST",body:[String:String] = [:]) async throws -> [String:Any] {
        guard origin.scheme == "https",origin.host != nil,origin.user == nil,origin.password == nil,origin.query == nil,origin.fragment == nil else { throw ImportError.invalid }
        if certificate != nil {
            let reply = try await certified(path,verb:verb,body:body)
            guard reply.Stage == "ok" else {throw reply}
            return reply.Body?.dictionary ?? [:]
        }
        var url = origin
        if url.path.isEmpty || url.path == "/" { url.appendPathComponent("nova-diagnostics") }
        var req = URLRequest(url:url.appendingPathComponent("v1/"+path),cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:10)
        req.httpMethod = verb
        if !token.isEmpty { req.setValue("Bearer "+token,forHTTPHeaderField:"Authorization") }
        if verb == "POST" { req.httpBody = try JSONEncoder().encode(body);req.setValue("application/json",forHTTPHeaderField:"Content-Type") }
        let session = URLSession(configuration:.ephemeral)
        defer { session.invalidateAndCancel() }
        let (bytes,response) = try await session.bytes(for:req,delegate:NoRedirect())
        guard let http = response as? HTTPURLResponse else {throw ImportError.invalid}
        guard http.statusCode == 200 else {throw NSError(domain:"Nova.HTTP",code:http.statusCode)}
        var data = Data()
        for try await byte in bytes { guard data.count < 65536 else { throw ImportError.limit };data.append(byte) }
        guard let json = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw ImportError.invalid }
        return json
    }
    func probe(attempt:UUID) async throws -> Bool {
        let session = attempt.uuidString, probe = UUID().uuidString, nonce = UUID().uuidString
        let info = try await call("sessions",body:["session_id":session])
        guard info["server_time"] is String else { throw ImportError.invalid }
        let response = try await call("probe",body:["session_id":session,"probe_id":probe,"nonce":nonce])
        guard response["probe_id"] as? String == probe,response["nonce"] as? String == nonce,response["server_time"] is String else { throw ImportError.invalid }
        let page = try await call("sessions/\(session)/events",verb:"GET")
        return (page["events"] as? [[String:Any]])?.contains { $0["probe_id"] as? String == probe && $0["phase"] as? String == "received" } == true
    }
}
struct AgentReply:Decodable,Error {
    let Source,Domain,Code:String?
    let TCP,TLSStarted:Bool?
    let Stage:String
    let Status:Int
    let TLS:Bool
    let FirstByte:Bool
    let TimedOut:Bool
    let Body:AgentBody?
    var summary:String {
        var parts = [reason]
        if TCP == true {parts.append("TCP сокет открыт")}
        if TLS {parts.append("TLS подтверждён")}
        else if TLSStarted == true {parts.append("TLS начат")}
        if Status > 0 {parts.append("HTTP \(Status)")}
        else if FirstByte {parts.append("Получен первый байт")}
        if TCP != true && !TLS && Status == 0 {parts.append("Удалённый этап не установлен")}
        parts.append("Источник " + (Source ?? "неизвестен"))
        parts.append("Домен " + (Domain ?? "неизвестен"))
        parts.append("Код " + (Code ?? "неизвестен"))
        return parts.joined(separator:" · ")
    }
    private var reason:String {
        switch Stage {
        case "connect":return "Нет соединения с агентом"
        case "tls":return "Не завершено TLS-соединение с агентом"
        case "http":return "Запрос отклонён"
        case "response":return "Нет полного ответа от агента"
        default:return "Проверьте параметры привязки агента"
        }
    }
}
func agentFailure(_ error:Error) -> String {
    if let reply = error as? AgentReply {return reply.summary}
    let e = error as NSError
    let safeDomains = ["Nova.HTTP",NSURLErrorDomain,NSPOSIXErrorDomain,NSCocoaErrorDomain,NEVPNErrorDomain]
    let domain = safeDomains.contains(e.domain) ? e.domain : "Nova"
    let stage = domain == "Nova.HTTP" ? "TLS подтверждён · HTTP \(e.code)" : "Точный этап недоступен"
    let source = domain == NSURLErrorDomain || domain == "Nova.HTTP" ? "URLSession" : "Nova / iOS"
    return "\(stage) · Источник \(source) · Домен \(domain) · Код \(e.code)"
}
struct AgentBody:Decodable {
    struct Event:Decodable {let probe_id:String;let phase:String}
    let token,probe_id,nonce,server_time:String?
    let events:[Event]?
    let session_seen,covered:Bool?
    let tcp_count,hello_count,incomplete_count,http_count:Int?
    var dictionary:[String:Any] {
        var value:[String:Any] = [:]
        value["token"] = token
        value["probe_id"] = probe_id
        value["nonce"] = nonce
        value["server_time"] = server_time
        value["session_seen"] = session_seen
        value["covered"] = covered
        value["tcp_count"] = tcp_count
        value["hello_count"] = hello_count
        value["incomplete_count"] = incomplete_count
        value["http_count"] = http_count
        value["events"] = events?.map {["probe_id":$0.probe_id,"phase":$0.phase]}
        return value
    }
}
