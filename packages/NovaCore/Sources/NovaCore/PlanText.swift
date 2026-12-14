import Foundation

public enum PlanText {
    public static func duration(_ days:Int) -> String {
        let ending:String
        switch (days % 100,days % 10) {
        case (11...14,_):ending = "дней"
        case (_,1):ending = "день"
        case (_,2...4):ending = "дня"
        default:ending = "дней"
        }
        return "\(days) \(ending)"
    }
    public static func confirmation(_ raw:String,switching:Bool,days:Int) -> String {
        var name = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        var prefix = ""
        if let first = name.first,first.unicodeScalars.contains(where:{$0.properties.isEmojiPresentation || $0.value == 0xFE0F}) {
            let rest = String(name.dropFirst()).trimmingCharacters(in:.whitespaces)
            if !rest.isEmpty {prefix = String(first)+" ";name = rest}
        }
        if switching {return "\(prefix)Перейти на тариф «\(name)»?"}
        return "\(prefix)Купить тариф «\(name)» на \(duration(days))?"
    }
}
