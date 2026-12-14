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
    let agent:JournalAgent?
    var windowEnd:Date? = nil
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

private func outboundCheck(_ tunnel:NETunnelProviderSession,tag:String) async -> XrayResult? {
    var request = Data([3])
    request.append(contentsOf:tag.utf8)
    let stream = AsyncStream<Data> { replies in
        let deadline = Task {
            try? await Task.sleep(nanoseconds:15_000_000_000)
            if !Task.isCancelled {replies.finish()}
        }
        replies.onTermination = { _ in deadline.cancel() }
        do {
            try tunnel.sendProviderMessage(request) { data in
                if let data {replies.yield(data)}
                replies.finish()
            }
        } catch {replies.finish()}
    }
    for await bytes in stream {
        return try? JSONDecoder().decode(XrayResult.self,from:bytes)
    }
    return nil
}

extension Model {
    // Both the quick button and the diagnostic flow use the extension's clock.
    // Never use the duration of a failed request or a local TCP connect as a ping.
    func pingInternet(_ node:Endpoint) async {
        guard !Task.isCancelled,activeRTC?.id == node.id,let target = currentTarget else {return}
        let network = path
        let sessionDate = since
        let result:XrayResult?
        if available,let tunnel = manager?.connection as? NETunnelProviderSession {
            result = await outboundCheck(tunnel,tag:node.outboundTag)
        } else {result = nil}
        guard !Task.isCancelled,activeRTC?.id == node.id,currentTarget == target,
              network == path,sessionDate == manager?.connection.connectedDate,
              manager?.connection.status == .connected else {return}
        let reading = result?.internetLatency(expected:node.outboundTag) ?? .failed
        latency[node.id] = reading
        let summary = result?.summary(expected:node.outboundTag).0 ??
            (available ? "Нет ответа от расширения VPN" : "Нет сетевого пути")
        let ms:Int
        if case .milliseconds(let value) = reading {ms = value} else {ms = 0}
        log("ping.https",summary,target:target,network:network + " · olcRTC",attempt:UUID(),
            state:reading.outcome,duration:ms)
    }

    func scheduleWindow(agent:Agent,attempt:UUID,started:Date,path:String,target:JournalTarget,error:Error) -> Bool {
        guard agent.certificate != nil,let failure = error as? AgentReply,
              ["connect","tls","response"].contains(failure.Stage),
              library.agents.contains(where:{$0.journal == agent.journal}) else {return false}
        var queue = library.pending ?? []
        let request = PendingProbe(id:attempt,probe:UUID(),origin:agent.origin,time:started,path:path,target:target,
                                   agent:agent.journal,windowEnd:Date())
        queue.append(request)
        library.pending = Array(queue.suffix(100))
        return true
    }

    var diagnosticEntries:[Entry] {
        guard let t = currentTarget,let id = library.history.first(where:{$0.stage == "network.path" && $0.target == t})?.attempt else {return []}
        return library.history.filter { $0.attempt == id && $0.state != "started" }.reversed()
    }
    func fullCheck(network:String,available:Bool,attempt:UUID = UUID(),xrayOnly:Bool = false) {
        if let task = diagnosticTask {task.cancel();return}
        guard let (sub,node) = current,canPing,!busy,!sub.revoked,agentTask == nil else {return}
        stopChecking()
        let target = JournalTarget(sub,node)
        let path = network + " · " + route
        let active = status == .connected
        let rtc = active && node.isRTC
        let stage = node.isNovaLink ? "nova.https" : "xray"
        let sessionDate = since
        if rtc {latency[node.id] = nil}
        let agent = xrayOnly ? nil : library.agent
        let tunnel = manager?.connection as? NETunnelProviderSession
        let snapshot = agent?.journal
        let clock = ProcessInfo.processInfo
        diagnosticTask = Task { @MainActor in
            defer {diagnosticTask = nil}
            @MainActor func record(_ stage:String,_ text:String,_ status:String,_ start:Double? = nil,_ elapsed:Int? = nil) {
                log(stage,text,start ?? clock.systemUptime,target:target,network:path,attempt:attempt,state:status,duration:elapsed,agent:snapshot)
            }
            @MainActor func stopped() -> Bool {
                if Task.isCancelled {record("stop","Остановлено или изменился маршрут","cancelled");return true}
                return false
            }
            record("network.path",network,available ? "ok" : "unavailable")
            record("vpn.session",active ? "Туннель запущен. Проверяем HTTPS через выбранный узел." : "Проверка до подключения VPN",active ? "ok" : "skipped")
            guard available else {
                if rtc {latency[node.id] = .failed}
                record(xrayOnly ? stage : "agent.http","На iPhone нет сетевого пути. Запрос не отправлен.","skipped")
                return
            }
            // This leg neither creates an agent session nor reads its credentials.
            if active,let tunnel {
                record(stage,"cp.cloudflare.com · HTTPS через выбранный узел","started")
                let sent = clock.systemUptime
                let wallStart = Date()
                let result = await outboundCheck(tunnel,tag:node.outboundTag)
                if stopped() {return}
                if rtc {
                    guard activeRTC?.id == node.id,network == self.path,sessionDate == tunnel.connectedDate,
                          tunnel.status == .connected else {record("stop","Маршрут изменился","cancelled");return}
                    latency[node.id] = result?.internetLatency(expected:node.outboundTag) ?? .failed
                }
                for step in (result?.Steps ?? []).prefix(97) {
                    let when = wallStart.addingTimeInterval(Double(step.OffsetMS)/1000)
                    let event = Entry(stage:"xray.dial",result:step.label,milliseconds:step.DurationMS,
                                      target:target,network:path,attempt:attempt,state:step.state,agent:snapshot,time:when)
                    library.history.insert(event,at:0)
                }
                let (text,state) = result?.summary(expected:node.outboundTag) ?? ("Нет ответа от расширения VPN","unavailable")
                let detail = node.isNovaLink ? text.replacingOccurrences(of:"Xray",with:"Nova Link") : text
                record(stage,detail,state,sent,state == "ok" ? result?.HTTPSMS : nil)
            } else {
                if rtc {latency[node.id] = .failed}
                record(stage,active ? "Расширение VPN недоступно" : "Для проверки подключите VPN",active ? "unavailable" : "skipped")
            }
            if xrayOnly {return}
            let dns = clock.systemUptime
            record("dns","Получение адреса","started")
            let (summary,dnsState) = await lookup(node.host)
            if stopped() {return}
            record("dns",summary,dnsState,dns)
            let tcpStage = active ? "tcp.vpn" : "tcp.direct"
            if node.isRTC {
                record("rtc","olcRTC · " + (node.options["provider"] ?? "") + " · пинг интернета измеряется по ответу HTTPS через активный туннель.","skipped")
            } else if node.kind == "hysteria2" {
                record(tcpStage,"Hysteria 2 использует QUIC поверх UDP. Проверяйте через Xray.","skipped")
            } else if dnsState != "failed" {
                record(tcpStage,"Открытие соединения","started")
                let (_,value,ms) = await Latency.timed(node)
                if stopped() {return}
                latency[node.id] = value
                record(tcpStage,value.detail(active:active,port:node.port),value.outcome,nil,ms)
            } else {record(tcpStage,"Нет адреса для TCP","skipped")}
            guard let agent else {
                record("agent.http","Агент не выбран. Для HTTPS и сверки с VPS привяжите его по QR.","skipped")
                return
            }
            let start = clock.systemUptime
            let system = "Системный маршрут iOS"
            let pending = PendingProbe(id:attempt,probe:UUID(),origin:agent.origin,time:Date(),path:path,target:target,agent:snapshot)
            record("agent.session",system + " · создание сеанса","started")
            do {
                let info = try await agent.call("sessions",body:["session_id":attempt.uuidString])
                if stopped() {return}
                guard info["server_time"] is String else {throw ImportError.invalid}
                record("agent.session",system + " · TLS подтверждён · HTTP 200","ok",start)
            } catch {
                if stopped() {return}
                let state = (error as? AgentReply)?.TimedOut == true ? "timeout" : "failed"
                let queued = scheduleWindow(agent:agent,attempt:attempt,started:pending.time,path:path,target:target,error:error)
                record("agent.session",system + " · " + agentFailure(error),state,start)
                record("agent.http",queued ? "Сеанс не подтверждён · ожидается сверка TCP с VPS" : "Сеанс не подтверждён · проба не отправлена","skipped")
                return
            }
            let nonce = UUID().uuidString
            let payload = ["session_id":attempt.uuidString,"probe_id":pending.probe.uuidString,"nonce":nonce]
            var queue = library.pending ?? []
            queue.append(pending)
            library.pending = Array(queue.suffix(100))
            let sent = clock.systemUptime
            record("agent.probe",system + " · запрос агенту","started")
            do {
                let response = try await agent.call("probe",body:payload)
                if stopped() {return}
                guard response["nonce"] as? String == nonce,response["probe_id"] as? String == pending.probe.uuidString else {throw ImportError.invalid}
                record("agent.probe",system + " · TLS подтверждён · HTTP 200 · контрольный ответ совпал","ok",sent)
            } catch {
                if stopped() {return}
                record("agent.probe",system + " · " + agentFailure(error),(error as? AgentReply)?.TimedOut == true ? "timeout" : "failed",sent)
            }
            await reconcile(pending,agent:agent,initial:true)
        }
    }

    func retryPending(manual:Bool = false) {
        guard !reconciling,diagnosticTask == nil,agentTask == nil,let items = library.pending,!items.isEmpty else {return}
        let due = items.filter { p in
            guard let end = p.windowEnd else {return true}
            return Date().timeIntervalSince(end) >= 12
        }
        guard !due.isEmpty,manual || Date() >= nextRetry else {return}
        nextRetry = Date().addingTimeInterval(60)
        reconciling = true
        Task {
            defer {reconciling = false}
            for p in due.prefix(5) {
                guard let a = library.agents.first(where:{$0.origin == p.origin && (p.agent == nil || p.agent?.id == $0.journal.id)}) else {continue}
                await reconcile(p,agent:a,initial:false)
            }
        }
    }

    private func reconcile(_ p:PendingProbe,agent:Agent,initial:Bool) async {
        if let end = p.windowEnd {
            await readWindow(p,end:end,agent:agent)
            return
        }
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
            } catch {text += " · " + agentFailure(error)}
        }
        guard library.pending?.contains(where:{$0.id == p.id}) == true else {return}
        if done {library.pending?.removeAll{$0.id == p.id}}
        if initial || done {
            log("agent.http","Сверка · системный маршрут iOS · " + text,target:p.target,network:p.path,attempt:p.id,state:result,agent:p.agent)
        }
    }

    private func readWindow(_ p:PendingProbe,end:Date,agent:Agent) async {
        let from = Int(p.time.timeIntervalSince1970)-2
        let until = min(from+60,Int(end.timeIntervalSince1970)+8)
        var text = "Срок сверки истёк. Данных о TCP нет."
        var state = "unavailable"
        if Date().timeIntervalSince(p.time)<86400 {
            do {
                let data = try await agent.call("observations/\(p.id.uuidString)/\(from)/\(until)",verb:"GET")
                guard let seen = data["session_seen"] as? Bool,let covered = data["covered"] as? Bool else {return}
                text = seen ? "VPS подтвердил сеанс по ID." : "Сеанс по ID не найден."
                if seen {state = "ok"}
                if covered,let tcp = data["tcp_count"] as? Int,let hello = data["hello_count"] as? Int,
                   let incomplete = data["incomplete_count"] as? Int,let http = data["http_count"] as? Int {
                    text += " За \(until-from+1) с по всему порту агента · принято TCP \(tcp) · ClientHello \(hello) · без завершения TLS \(incomplete) · HTTP \(http). Счётчики не определяют устройство."
                } else {text += " Нет полного интервала наблюдения."}
            } catch {
                if let failure = error as? AgentReply,[401,403,404].contains(failure.Status) {
                    text = "Сверка недоступна · " + failure.summary
                } else {return}
            }
        }
        guard library.pending?.contains(where:{$0.id == p.id}) == true else {return}
        library.pending?.removeAll{$0.id == p.id}
        log("agent.window",text,target:p.target,network:p.path,attempt:p.id,state:state,agent:p.agent)
    }
}
