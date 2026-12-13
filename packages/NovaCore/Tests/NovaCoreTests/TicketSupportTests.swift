import Foundation
import XCTest
import NovaCore

final class TicketSupportTests:XCTestCase {
    func testListAndReplyPermissions() throws {
        let list = try Cabinet.decode(Cabinet.Tickets.self,Data(#"""
        {"items":[
          {"id":1,"title":"А","status":"closed","is_reply_blocked":false},
          {"id":2,"title":"Б","status":"open","is_reply_blocked":true},
          {"id":3,"title":"В","status":"answered","created_at":"2026-03-14T01:02:03Z"},
          {"id":4,"title":"Г","status":"pending","closed_at":"2026-03-14T01:05:03Z"}
        ],"pages":2}
        """#.utf8))
        XCTAssertEqual(list.pages,2)
        XCTAssertEqual(list.items.map(\.canReply),[false,false,true,false])
        XCTAssertEqual(list.items.map(\.statusTitle),["Закрыто","Ответы отключены","Есть ответ","Закрыто"])
        XCTAssertNotNil(list.items[2].createdAt)
    }

    func testTextAndAttachmentValidation() throws {
        XCTAssertNil(Cabinet.TicketDraft(title:"  аб ",message:"Вопрос",count:0))
        XCTAssertNil(Cabinet.TicketDraft(title:nil,message:"   ",count:0))
        XCTAssertNil(Cabinet.TicketDraft(title:String(repeating:"я",count:256),message:"Текст",count:0))
        XCTAssertNil(Cabinet.TicketDraft(title:nil,message:String(repeating:"я",count:4001),count:0))
        XCTAssertNil(Cabinet.TicketDraft(title:nil,message:"",count:11))
        XCTAssertNotNil(Cabinet.TicketDraft(title:nil,message:"",count:10))
        let draft = try XCTUnwrap(Cabinet.TicketDraft(title:" Тема ",message:"  Текст\n",count:0))
        let body = try XCTUnwrap(draft.payload([]))
        XCTAssertEqual(body["title"] as? String,"Тема")
        XCTAssertEqual(body["message"] as? String,"Текст")
        XCTAssertNil(body["media_items"])
    }

    func testReplyWithMultipleFilesRequiresAllUploadReceipts() throws {
        let draft = try XCTUnwrap(Cabinet.TicketDraft(title:nil,message:"",count:2))
        let uploads = try Cabinet.decode([Cabinet.TicketUpload].self,Data(#"""
        [{"file_id":"first","media_type":"photo"},{"file_id":"second","media_type":"video"}]
        """#.utf8))
        XCTAssertNil(draft.payload([uploads[0]]))
        let body = try XCTUnwrap(draft.payload(uploads))
        XCTAssertNil(body["title"])
        XCTAssertEqual(body["media_type"] as? String,"photo")
        XCTAssertEqual(body["media_file_id"] as? String,"first")
        let items = try XCTUnwrap(body["media_items"] as? [[String:String]])
        XCTAssertEqual(items,[["type":"photo","file_id":"first"],["type":"video","file_id":"second"]])
        XCTAssertTrue(JSONSerialization.isValidJSONObject(body))
    }

    func testMultipartAndLimits() throws {
        XCTAssertNil(Cabinet.TicketBody(file:Data(),format:.jpg))
        XCTAssertNil(Cabinet.TicketBody(file:Data(count:Cabinet.TicketBody.maxBytes+1),format:.mp4))
        for format:Cabinet.TicketBody.Format in [.jpg,.mov,.mp4] {
            let bytes = Data([0,255,1,13,10,9])
            let body = try XCTUnwrap(Cabinet.TicketBody(file:bytes,format:format))
            let header = String(decoding:body.bytes.prefix(250),as:UTF8.self)
            XCTAssertTrue(header.contains("name=\"media_type\"\r\n\r\n\(format.kind)\r\n"))
            XCTAssertTrue(header.contains("name=\"file\"; filename=\"attachment.\(format.rawValue)\""))
            let suffix = bytes + Data("\r\n--\(body.boundary)--\r\n".utf8)
            XCTAssertEqual(body.bytes.suffix(suffix.count),suffix)
        }
    }

    func testAttachmentFormatsAndOwnerScopedURLs() throws {
        let ticket = try Cabinet.decode(Cabinet.Ticket.self,Data(#"""
        {"id":1,"title":"Вопрос","status":"closed","messages":[
          {"id":2,"is_from_admin":false,"media_type":"photo","media_file_id":"attachment_123456","media_token":"example"},
          {"id":3,"is_from_admin":true,"media_items":[{"type":"video","file_id":"attachment_123457","token":"example"},{"type":"photo","file_id":"attachment_123458"}]},
          {"id":4,"is_from_admin":true,"media_items":[{"type":"video","file_id":"../attachment_1234","token":"example"}]}
        ]}
        """#.utf8))
        let messages = try XCTUnwrap(ticket.messages)
        XCTAssertEqual(messages.map(\.isFromAdmin),[false,true,true])
        XCTAssertEqual(messages.map{$0.attachments.count},[1,2,1])
        let first = try XCTUnwrap(messages[0].attachments[0].downloadURL)
        XCTAssertEqual(first.host,Cabinet.home.host)
        XCTAssertEqual(first.path,"/api/cabinet/media/attachment_123456")
        XCTAssertNotNil(messages[1].attachments[0].downloadURL)
        XCTAssertNil(messages[1].attachments[1].downloadURL)
        XCTAssertNil(messages[2].attachments[0].downloadURL)
    }
}
