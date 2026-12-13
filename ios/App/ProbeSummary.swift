import SwiftUI
import NovaCore

struct ProbeSummary:View {
    @EnvironmentObject var m:Model
    var body:some View {
        let events = m.diagnosticEntries
        if !events.isEmpty {
            Section {
                if let id = events.first?.attempt {
                    Text("Проверка № "+String(id.uuidString.prefix(8))).font(.caption.monospaced())
                    if let response = events.last(where:{$0.stage == "agent.http" || $0.stage == "agent.window"}) {
                        Label(response.result,systemImage:response.state == "ok" ? "checkmark.seal.fill" : "questionmark.circle")
                            .font(.subheadline.weight(.semibold))
                    } else if m.library.pending?.contains(where:{$0.id == id}) == true {
                        Label("Ожидаем подтверждение от VPS",systemImage:"clock")
                    }
                }
                if m.diagnosticTask != nil {ProgressView("Идёт проверка…")}
                if let agent = events.first?.agent {
                    Text(agent.name + " · " + agent.label).font(.caption)
                } else if events.contains(where:{$0.stage == "transport"}) {
                    Text("В этой записи выбор агента не сохранён.").font(.caption)
                }
                if let control = events.last(where:{$0.stage == "xray" || $0.stage == "nova.https"}) {
                    Text(control.state == "ok" ? "Передача подтверждена" : "Передача не подтверждена").font(.headline)
                }
                ForEach(events.filter {$0.stage != "agent.http" && $0.stage != "agent.window"}) {e in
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
            } footer:{Text("После обрыва сверка TCP доступна через 12 секунд. Откройте Nova после восстановления сети. Счётчики относятся ко всему порту агента. Только запись с ID подтверждает сеанс.")}
        }
    }
}
