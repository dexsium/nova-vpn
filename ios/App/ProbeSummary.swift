import SwiftUI
import NovaCore

struct ProbeSummary:View {
    @EnvironmentObject var m:Model
    var body:some View {
        let events = m.diagnosticEntries
        let first = events.first {["failed","timeout","unavailable"].contains($0.state ?? "")}
        let last = events.prefix { $0.id != first?.id }.last { $0.state == "ok" }
        if !events.isEmpty {
            Section {
                if let id = events.first?.attempt {
                    Text("Проверка № "+String(id.uuidString.prefix(8))).font(.caption.monospaced())
                    if let response = events.last(where:{$0.stage == "agent.http"}) {
                        Label(response.result,systemImage:response.state == "ok" ? "checkmark.seal.fill" : "questionmark.circle")
                            .font(.subheadline.weight(.semibold))
                    } else if m.library.pending?.contains(where:{$0.id == id}) == true {
                        Label("Ожидаем подтверждение от VPS",systemImage:"clock")
                    }
                }
                if m.diagnosticTask != nil {ProgressView("Идёт проверка…")}
                if let first {
                    Text("Первый сбой или пробел в данных · "+first.title).font(.headline)
                    Text(first.result)
                }
                if let last { Text("Подтверждено · "+last.title).font(.subheadline) }
                ForEach(events.filter {$0.stage != "agent.http"}) {e in
                    VStack(alignment:.leading,spacing:4) {
                        Text(e.title).font(.caption).foregroundStyle(.secondary)
                        EventResult(event:e)
                    }
                }
                CopyLog(text:Journal.report(events),label:"Скопировать проверку")
            } header:{Text("Результат по этапам")} footer:{
                Text("Время запроса к VPS не измеряет потери пакетов. Внутренние этапы REALITY и точка потери между узлами могут быть неизвестны.")
            }
        }
        if let n = m.library.pending?.count,n > 0 {
            Section {
                Button(m.reconciling ? "Сверка с VPS…" : "Сверить с VPS · \(n)") {m.retryPending(manual:true)}
                    .disabled(m.reconciling || m.diagnosticTask != nil)
            } footer:{Text("Запрашиваем только события прежних попыток. Для автоматической сверки откройте Nova после восстановления сети.")}
        }
    }
}
