import SwiftUI
import NovaCore
import PhotosUI
import UniformTypeIdentifiers
import AVKit
import ImageIO

// The picker and URLSession own their temporary files. Keep only a protected
// local copy while this attachment is in the draft or open in the thread.
final class SupportFile:Transferable,Identifiable, @unchecked Sendable {
    let id = UUID()
    let url:URL
    let format:Cabinet.TicketBody.Format
    let size:Int

    static var transferRepresentation:some TransferRepresentation {
        FileRepresentation(importedContentType:.movie) { file in
            try SupportFile(source:file.file,isVideo:true)
        }
        FileRepresentation(importedContentType:.image) { file in
            try SupportFile(source:file.file,isVideo:false)
        }
    }

    init(source:URL,isVideo:Bool) throws {
        let data:Data
        let kind:Cabinet.TicketBody.Format
        if isVideo {
            guard let length = try source.resourceValues(forKeys:[.fileSizeKey]).fileSize,
                  length <= Cabinet.TicketBody.maxBytes else {throw ShopFailure.notice("Выберите видео до 10 МБ.")}
            data = try Data(contentsOf:source,options:.mappedIfSafe)
            guard data.count >= 12,data[4..<8].elementsEqual("ftyp".utf8) else {
                throw ShopFailure.notice("Выберите видео в формате MP4 или MOV.")
            }
            kind = data[8..<12].elementsEqual("qt  ".utf8) ? .mov : .mp4
        } else {
            // Normalise HEIC and orientation without forwarding original EXIF metadata.
            let options:[CFString:Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceThumbnailMaxPixelSize:2560
            ]
            guard let input = CGImageSourceCreateWithURL(source as CFURL,nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(input,0,options as CFDictionary),
                  let jpeg = UIImage(cgImage:image).jpegData(compressionQuality:0.87) else {
                throw ShopFailure.notice("Не удалось прочитать фото. Выберите другой файл.")
            }
            data = jpeg
            kind = .jpg
        }
        guard !data.isEmpty,data.count <= Cabinet.TicketBody.maxBytes else {
            throw ShopFailure.notice("Размер вложения должен быть не больше 10 МБ.")
        }
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(kind.rawValue)
        try data.write(to:target,options:[.atomic,.completeFileProtection])
        url = target
        format = kind
        size = data.count
    }

    deinit {try? FileManager.default.removeItem(at:url)}

    func multipart() async throws -> Cabinet.TicketBody {
        let data = try Data(contentsOf:url,options:.mappedIfSafe)
        guard let body = Cabinet.TicketBody(file:data,format:format) else {throw ShopFailure.invalid}
        return body
    }

    static func downloaded(_ source:URL,video:Bool) async throws -> SupportFile {
        defer {try? FileManager.default.removeItem(at:source)}
        return try SupportFile(source:source,isVideo:video)
    }
}

struct TicketAttachmentView:View {
    @EnvironmentObject private var shop:Shop
    let media:Cabinet.TicketMedia
    @State private var file:SupportFile?
    @State private var loading = false
    @State private var failed = false
    @State private var player:AVPlayer?
    @State private var preview = false

    var body:some View {
        let video = media.type == "video"
        if media.downloadURL != nil && (video || media.type == "photo") {
            Button {
                if file != nil {preview = true} else {Task {await open()}}
            } label:{
                HStack {
                    if loading {ProgressView().tint(.white)}
                    Label(video ? "Открыть видео":"Открыть фото",systemImage:video ? "play.rectangle":"photo")
                }.font(.subheadline.bold()).frame(minHeight:34)
            }.buttonStyle(.plain).disabled(loading)
                .sheet(isPresented:$preview,onDismiss:{player?.pause();player = nil;file = nil}) {
                    NavigationStack {
                        Group {
                            if !shop.authorized || shop.locked {Image(systemName:"lock")}
                            else if let file {
                                if video {
                                    VideoPlayer(player:player)
                                        .onAppear {player = AVPlayer(url:file.url)}
                                        .onDisappear {player?.pause()}
                                } else if let image = UIImage(contentsOfFile:file.url.path) {
                                    Image(uiImage:image).resizable().scaledToFit()
                                } else {Text("Не удалось открыть фото.")}
                            }
                        }
                        .navigationTitle(video ? "Видео":"Фото").navigationBarTitleDisplayMode(.inline)
                        .toolbar {ToolbarItem(placement:.confirmationAction) {Button("Готово") {preview = false}}}
                    }
                }
                .onChange(of:shop.locked) { locked in
                    if locked {player?.pause();preview = false;file = nil}
                }
            if failed {
                Text("Не удалось открыть вложение. Потяните страницу вниз, чтобы обновить переписку.")
                    .font(.footnote)
            }
        } else {Link("Открыть вложение в кабинете",destination:Cabinet.home)}
    }

    private func open() async {
        guard !loading else {return}
        loading = true
        failed = false
        defer {loading = false}
        do {
            let url = try await shop.ticketFile(media)
            let result = try await SupportFile.downloaded(url,video:media.type == "video")
            guard shop.authorized,!shop.locked,!Task.isCancelled else {return}
            file = result
            preview = true
        } catch {failed = true}
    }
}
