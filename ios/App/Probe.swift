import Foundation
import Network
import NetworkExtension
import NovaCore

struct PendingProbe:Codable,Identifiable {
    let id:UUID
    let probe:UUID
    let origin:URL
    let time:Date
    let path:String
    let target:JournalTarget
}

private func lookup(_ host:String) async -> (String,String) {
    if IPv4Address(host) != nil || IPv6Address(host) != nil {return ("IP-адрес · DNS не нужен","skipped")}
    return await Task.detached {
        var info:UnsafeMutablePointer<addrinfo>?
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        let code = getaddrinfo(host,nil,&hints,&info)
        guard code == 0,let first = info else {return ("Не получен адрес · DNS \(code)","failed")}
        defer {freeaddrinfo(first)}
        var families = Set<String>()
        while let p = info {
            if p.pointee.ai_family == AF_INET {families.insert("IPv4")}
            if p.pointee.ai_family == AF_INET6 {families.insert("IPv6")}
            info = p.pointee.ai_next
        }
        return ("Получены адреса · "+families.sorted().joined(separator:", "),"ok")
    }.value
}

extension Model {
    var diagnosticEntries:[Entry] {
        guard let t = currentTarget,let id = library.history.first(where:{$0.stage == "network.path" && $0.target == t})?.attempt else {return []}
        return library.history.filter { $0.attempt == id && $0.state != "started" }.reversed()
    }
    func fullCheck(network:String,available:Bool) {
        if let task = diagnosticTask {task.cancel();return}
        guard let (sub,node) = current,canPing,!busy,!sub.revoked,agentTask == nil else {return}
        stopChecking()
        let target = JournalTarget(sub,node)
        let path = network + " · " + route
        let attempt = UUID()
        let active = status == .connected
        let agent = library.agent
        let tunnel = manager?.connection as? NETunnelProviderSession
        let clock = ProcessInfo.processInfo
        diagnosticTask = Task { @MainActor in
            defer {diagnosticTask = nil}
            @MainActor func record(_ stage:String,_ text:String,_ status:String,_ start:Double? = nil,_ elapsed:Int? = nil) {
                log(stage,text,start ?? clock.systemUptime,target:target,network:path,attempt:attempt,state:status,duration:elapsed)
            }
            @MainActor func stopped() -> Bool {
                if Task.isCancelled {record("stop","Остановлено или изменился маршрут","cancelled");return true}
                return false
            }
            record("network.path",network,available ? "ok" : "unavailable")
            record("vpn.session",active ? "Туннель запущен. Передача ещё не подтверждена." : "Проверка до подключения VPN",active ? "ok" : "skipped")
            guard available else {
                record("agent.http","На iPhone нет сетевого пути. Запрос не отправлен.","skipped")
                return
            }
            let dns = clock.systemUptime
            record("dns","Получение адреса","started")
            let (summary,dnsState) = await lookup(node.host)
            if stopped() {return}
            record("dns",summary,dnsState,dns)
            if dnsState != "failed" {
                record("tcp","Открытие соединения","started")
                let (_,value,ms) = await Latency.timed(node)
                if stopped() {return}
                latency[node.id] = value
                record("tcp",value.summary,value.outcome,nil,ms)
            } else {record("tcp","Нет адреса для TCP","skipped")}
            guard let agent else {
                record("agent.http","Агент не выбран. Для HTTPS и сверки с VPS привяжите его по QR.","skipped")
                return
            }
            guard !active || tunnel != nil else {record("transport","Расширение VPN недоступно","unavailable");return}
            let start = clock.systemUptime
            record("transport",active ? "Проверка через Xray" : "Соединение с агентом","started")
            let pending = PendingProbe(id:attempt,probe:UUID(),origin:agent.origin,time:Date(),path:path,target:target)
            do {
                let info = try await agent.call("sessions",body:["session_id":attempt.uuidString])
                if stopped() {return}
                guard info["server_time"] is String else {throw ImportError.invalid}
                record("transport","Агент создал сеанс HTTPS · "+(active ? "системный маршрут" : "до подключения VPN"),"ok",start)
                let nonce = UUID().uuidString
                let payload = ["session_id":attempt.uuidString,"probe_id":pending.probe.uuidString,"nonce":nonce]
                var queue = library.pending ?? []
                queue.append(pending)
                library.pending = Array(queue.suffix(100))
                let sent = clock.systemUptime
                record("data","Контрольный запрос","started")
                let response:[String:Any]
                if agent.certificate != nil {
                    let reply = try await agent.certified("probe",body:payload,tunnel:active ? tunnel : nil)
                    if stopped() {return}
                    guard reply.Stage == "ok" else {throw reply}
                    if reply.TLS {record("tls",active ? "Сертификат агента проверен через Xray" : "Сертификат агента проверен","ok")}
                    response = reply.Body?.dictionary ?? [:]
                } else {
                    response = try await agent.call("probe",body:payload)
                    if stopped() {return}
                    record("tls","HTTPS агента · системный маршрут","ok")
                }
                guard response["nonce"] as? String == nonce,response["probe_id"] as? String == pending.probe.uuidString else {throw ImportError.invalid}
                record("data",active && agent.certificate != nil ? "Контрольный ответ через Xray совпал" : "Контрольный ответ HTTPS совпал","ok",sent)
            } catch {
                if stopped() {return}
                let dispatched = library.pending?.contains(where:{$0.id == attempt}) == true
                if let failure = error as? AgentReply {
                    let stage = failure.Stage == "tls" ? "tls" : (failure.Stage == "connect" ? "transport" : "data")
                    record(stage,failure.summary,failure.TimedOut ? "timeout" : "failed",start)
                } else {
                    record(dispatched ? "data" : "transport",dispatched ? "Нет проверенного ответа на контрольный запрос" : "Не удалось создать сеанс HTTPS. Проверка на VPS не отправлена.","failed",start)
                }
                if !dispatched {
                    record("agent.http","Контрольный запрос не отправлен. Создание сеанса не подтверждено.","skipped")
                    return
                }
            }
            if stopped() {return}
            await reconcile(pending,agent:agent,initial:true)
        }
    }

    func retryPending(manual:Bool = false) {
        guard !reconciling,diagnosticTask == nil,agentTask == nil,let items = library.pending,!items.isEmpty else {return}
        guard manual || Date() >= nextRetry else {return}
        nextRetry = Date().addingTimeInterval(60)
        reconciling = true
        Task {
            defer {reconciling = false}
            for p in items.prefix(5) {
                guard let a = library.agents.first(where:{$0.origin == p.origin}) else {continue}
                await reconcile(p,agent:a,initial:false)
            }
        }
    }

    private func reconcile(_ p:PendingProbe,agent:Agent,initial:Bool) async {
        var text = "Серверное подтверждение пока недоступно. Сверка повторится при открытом приложении."
        var result = "unavailable"
        var done = false
        if Date().timeIntervalSince(p.time) >= 86400 {
            done = true
            text = "Срок хранения на VPS истёк. Подтверждения нет."
        } else {
            do {
                let page = try await agent.call("sessions/\(p.id.uuidString)/events",verb:"GET")
                if let list = page["events"] as? [[String:Any]] {
                    let phases = list.filter {$0["probe_id"] as? String == p.probe.uuidString}.compactMap{$0["phase"] as? String}
                    if phases.contains("received") {
                        done = true
                        text = "VPS подтвердил получение"
                        result = "ok"
                        if phases.contains("write_failed") {text += " · ошибка записи ответа";result = "failed"}
                        else if phases.contains("write_finished") {text += " · ответ записан"}
                    } else if Date().timeIntervalSince(p.time) > 90 {
                        done = true
                        text = "У агента нет события приёма. Место потери неизвестно."
                    }
                }
            } catch {}
        }
        guard library.pending?.contains(where:{$0.id == p.id}) == true else {return}
        if done {library.pending?.removeAll{$0.id == p.id}}
        if initial || done {
            log("agent.http",text,target:p.target,network:p.path,attempt:p.id,state:result)
        }
    }
}
