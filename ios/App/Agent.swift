import Foundation
import NovaCore

struct Pairing:Decodable {
    let origin:URL
    let secret:String
}
struct Agent:Codable {
    let origin:URL
    var token:String
    func call(_ path:String,verb:String = "POST",body:[String:String] = [:]) async throws -> [String:Any] {
        guard origin.scheme == "https",origin.host != nil,origin.user == nil,origin.password == nil,origin.query == nil,origin.fragment == nil else { throw ImportError.invalid }
        var url = origin
        if url.path.isEmpty || url.path == "/" { url.appendPathComponent("nova-diagnostics") }
        var req = URLRequest(url:url.appendingPathComponent("v1/"+path),cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:10)
        req.httpMethod = verb
        if !token.isEmpty { req.setValue("Bearer "+token,forHTTPHeaderField:"Authorization") }
        if verb == "POST" { req.httpBody = try JSONEncoder().encode(body);req.setValue("application/json",forHTTPHeaderField:"Content-Type") }
        let session = URLSession(configuration:.ephemeral)
        defer { session.invalidateAndCancel() }
        let (bytes,response) = try await session.bytes(for:req,delegate:NoRedirect())
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ImportError.denied }
        var data = Data()
        for try await byte in bytes { guard data.count < 65536 else { throw ImportError.limit };data.append(byte) }
        guard let json = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw ImportError.invalid }
        return json
    }
    func probe() async throws -> Bool {
        let session = UUID().uuidString, probe = UUID().uuidString, nonce = UUID().uuidString
        let info = try await call("sessions",body:["session_id":session])
        guard info["server_time"] is String else { throw ImportError.invalid }
        let response = try await call("probe",body:["session_id":session,"probe_id":probe,"nonce":nonce])
        guard response["probe_id"] as? String == probe,response["nonce"] as? String == nonce,response["server_time"] is String else { throw ImportError.invalid }
        let page = try await call("sessions/\(session)/events",verb:"GET")
        return (page["events"] as? [[String:Any]])?.contains { $0["probe_id"] as? String == probe && $0["phase"] as? String == "received" } == true
    }
}
