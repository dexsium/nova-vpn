import SwiftUI
import NovaCore
import UIKit

private struct NetworkTag:View {
    let link:JournalNetwork
    private var style:(icon:String,color:Color) {
        switch link {
        case .wifi:return ("wifi",.blue)
        case .cellular:return ("antenna.radiowaves.left.and.right",.green)
        case .ethernet:return ("cable.connector",.teal)
        case .offline:return ("wifi.slash",.orange)
        case .unknown:return ("questionmark.circle",.secondary)
        }
    }
    var body:some View {
        Label(link.label,systemImage:style.icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(style.color)
            .padding(.horizontal,8).padding(.vertical,4)
            .background(style.color.opacity(0.12),in:Capsule())
    }
}

struct EventResult:View {
    let event:Entry
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            NetworkTag(link:event.connection)
            Text(event.result).font(.subheadline.weight(.medium))
                .foregroundStyle(event.state == "ok" ? Color.green : (["failed","timeout"].contains(event.state ?? "") ? Color.orange : Color.primary))
            HStack {
                Text(event.time.formatted(date:.abbreviated,time:.standard))
                if event.state != "started" && event.milliseconds > 0 {Text("· \(event.milliseconds) мс")}
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

struct Row:View {
    let event:Entry
    var body:some View {
        DisclosureGroup {
            if let record = event.inspection { InspectionDetails(record:record) }
            if let t = event.target {
                Text(t.address).textSelection(.enabled)
                Text(t.profile)
                Text(t.alias)
            } else if event.stage == "tcp" {Text("В старой записи сервер не сохранён.")}
            if let n = event.network {Text(n)}
            CopyLog(text:Journal.report([event]),label:"Скопировать запись")
        } label:{
            VStack(alignment:.leading,spacing:5) {
                Text([event.title,event.appVersion].compactMap{$0}.joined(separator:" · "))
                    .font(.caption).foregroundStyle(.secondary)
                if let record = event.inspection {Text(record.destination.address).font(.headline)}
                if let t = event.target {
                    Text(event.stage.hasPrefix("agent.") ? t.address : t.name).font(.headline)
                    if t.alias != "Агент" {Text(t.alias).font(.caption.monospaced())}
                }
                if let a = event.agent {Text(a.name + " · " + a.label).font(.caption)}
                if let id = event.attempt {Text("№"+String(id.uuidString.prefix(8))).font(.caption.monospaced())}
                EventResult(event:event)
            }.padding(.vertical,4)
        }
    }
}

struct CopyLog:View {
    let text:String
    var label = "Скопировать"
    @State private var copied = false
    var body:some View {
        Button {
            UIPasteboard.general.setItems([["public.utf8-plain-text":text]],options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(600)])
            copied = true
        } label:{
            Label(copied ? "Скопировано" : label,systemImage:copied ? "checkmark" : "doc.on.doc")
        }.disabled(text.isEmpty).buttonStyle(.borderless)
            .task(id:copied) {
                guard copied else {return}
                try? await Task.sleep(nanoseconds:2_000_000_000)
                copied = false
            }
    }
}

struct History:View {
    @EnvironmentObject var m:Model
    @State private var filter = ""
    @State private var connection:JournalNetwork?
    @State private var clear = false
    var body:some View {
        let events = m.library.history.filter {$0.matches(filter,connection:connection)}
        NavigationStack {
            List {
                NovaListHeading("Журнал")
                Section {
                    Picker("Сеть",selection:$connection) {
                        Text("Все сети").tag(nil as JournalNetwork?)
                        ForEach(JournalNetwork.allCases,id:\.self) { link in
                            Text(link.label).tag(Optional(link))
                        }
                    }.pickerStyle(.menu)
                    CopyLog(text:Journal.report(events))
                    NavigationLink("Экспорт TXT или JSONL") {ExportPreview(entries:events)}
                        .disabled(events.isEmpty)
                    DisclosureGroup("Где найти отчёт об отключении?") {
                        VStack(alignment:.leading,spacing:10) {
                            Text("Запомните местное время отключения и версию в строке «Подключение VPN». В скопированном журнале время указано в UTC.")
                            Text("На iPhone откройте Настройки → Конфиденциальность и безопасность → Аналитика и улучшения → Данные аналитики.")
                            Text("Ищите PacketTunnel…ips с тем же временем и версией. Если его нет, проверьте JetsamEvent за эту минуту. При обычном отключении отчёта о сбое может не быть.")
                        }.font(.subheadline)
                    }
                } footer:{Text("В буфер попадут показанные записи (\(events.count)). Вместо имён и адресов серверов используются псевдонимы.")}
                if events.isEmpty {Text(m.library.history.isEmpty ? "Событий пока нет" : "Нет совпадений")}
                ForEach(events) {e in
                    Row(event:e).swipeActions {
                        Button("Удалить",role:.destructive){m.library.history.removeAll{$0.id == e.id};m.save()}
                    }
                }
            }.novaPageNavigation("Журнал").searchable(text:$filter,prompt:"Сервер, сеть, этап или результат")
            .toolbar {
                ToolbarItem(placement:.navigationBarTrailing) {
                    Button(role:.destructive) {clear = true} label:{ Image(systemName:"trash").foregroundStyle(.red) }
                        .accessibilityLabel("Очистить журнал").disabled(m.library.history.isEmpty)
                }
            }
            .confirmationDialog("Удалить все записи журнала?",isPresented:$clear,titleVisibility:.visible) {
                Button("Удалить все записи",role:.destructive){m.library.history = [];m.library.pending = [];m.save()}
            }
        }
    }
}

struct ExportPreview: View {
    let entries:[Entry]
    @State private var machine = false
    var body: some View {
        let report = Journal.report(entries,json:machine)
        VStack {
            NovaPageHeading("Экспорт")
            Picker("Формат",selection:$machine) {
                Text("TXT").tag(false)
                Text("JSONL").tag(true)
            }.pickerStyle(.segmented)
            ScrollView { Text(report).textSelection(.enabled) }
            HStack {
                CopyLog(text:report)
                Spacer()
                ShareLink(item:report) {Label("Поделиться",systemImage:"square.and.arrow.up")}
            }
        }.padding().novaPageNavigation("Экспорт")
    }
}
