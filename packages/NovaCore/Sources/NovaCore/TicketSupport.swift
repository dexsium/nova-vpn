import Foundation

extension Cabinet {
    public struct TicketMedia:Decodable {
        public let type,fileId:String
        public let token,caption:String?

        public var downloadURL:URL? {
            guard let token, !token.isEmpty, token.utf8.count <= 512,
                  (16...256).contains(fileId.utf8.count),
                  fileId.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
                      || (48...57).contains($0) || $0 == 45 || $0 == 95 }),
                  var url = URLComponents(url:Cabinet.home,resolvingAgainstBaseURL:false) else {return nil}
            url.path = "/api/cabinet/media/" + fileId
            url.queryItems = [URLQueryItem(name:"token",value:token)]
            return url.url
        }
    }

    public struct TicketUpload:Decodable {
        public let fileId,mediaType:String
    }

    public struct TicketBody {
        public enum Format:String {
            case jpg,mp4,mov
            public var kind:String {self == .jpg ? "photo" : "video"}
            private var mime:String {
                switch self {
                case .jpg:return "image/jpeg"
                case .mp4:return "video/mp4"
                case .mov:return "video/quicktime"
                }
            }
            fileprivate var fileHeader:String {
                "Content-Disposition: form-data; name=\"file\"; filename=\"attachment.\(rawValue)\"\r\nContent-Type: \(mime)"
            }
        }
        public static let maxBytes = 10 * 1024 * 1024
        public let boundary:String
        public let bytes:Data

        public init?(file:Data,format:Format) {
            guard !file.isEmpty,file.count <= Self.maxBytes else {return nil}
            let marker = "Nova-" + UUID().uuidString
            var body = Data("--\(marker)\r\nContent-Disposition: form-data; name=\"media_type\"\r\n\r\n\(format.kind)\r\n".utf8)
            body.append(contentsOf:"--\(marker)\r\n\(format.fileHeader)\r\n\r\n".utf8)
            body.append(file)
            body.append(contentsOf:"\r\n--\(marker)--\r\n".utf8)
            bytes = body
            boundary = marker
        }
    }

    public struct TicketDraft {
        public static let maxFiles = 10
        public let title:String?
        public let message:String
        public let count:Int
        public init?(title:String?,message:String,count:Int) {
            let topic = title?.trimmingCharacters(in:.whitespacesAndNewlines)
            let text = message.trimmingCharacters(in:.whitespacesAndNewlines)
            if let topic, !(3...255).contains(topic.unicodeScalars.count) {return nil}
            guard (0...Self.maxFiles).contains(count), text.unicodeScalars.count <= 4000,
                  !text.isEmpty || count > 0 else {return nil}
            self.title = topic
            self.message = text
            self.count = count
        }
        public func payload(_ receipts:[TicketUpload]) -> [String:Any]? {
            guard receipts.count == count,receipts.allSatisfy({
                ["photo","video"].contains($0.mediaType) && (1...255).contains($0.fileId.utf8.count)
            }) else {return nil}
            var data:[String:Any] = ["message":message]
            if let title {data["title"] = title}
            if let first = receipts.first {
                data["media_type"] = first.mediaType
                data["media_file_id"] = first.fileId
                data["media_items"] = receipts.map {["type":$0.mediaType,"file_id":$0.fileId]}
            }
            return data
        }
    }
}

public extension Cabinet.Ticket {
    var isClosed:Bool {closedAt != nil || status.lowercased() == "closed"}
    var canReply:Bool {!isClosed && isReplyBlocked != true}
    var statusTitle:String {
        if isClosed {return "Закрыто"}
        if isReplyBlocked == true {return "Ответы отключены"}
        switch status.lowercased() {
        case "open":return "Открыто"
        case "answered":return "Есть ответ"
        case "pending":return "Ожидает ответа"
        default:return "В работе"
        }
    }
}

public extension Cabinet.Reply {
    var attachments:[Cabinet.TicketMedia] {
        if let mediaItems, !mediaItems.isEmpty {return mediaItems}
        guard let mediaType,let mediaFileId else {return []}
        return [Cabinet.TicketMedia(type:mediaType,fileId:mediaFileId,token:mediaToken,caption:mediaCaption)]
    }
}
