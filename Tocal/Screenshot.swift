import AppKit
import SwiftUI
import Vision
import ImageIO
import UniformTypeIdentifiers

enum ClipboardInput {
    case text(String)
    case image(Data)
    case file(URL)

    enum Failure: LocalizedError {
        case empty, unreadable, noText, multipleFiles
        var errorDescription: String? {
            switch self {
            case .empty: return "请先复制文字或一张截图。"
            case .unreadable: return "无法读取图片，请重新截图。"
            case .noText: return "图片中没有识别到文字，请截取清晰的日程区域。"
            case .multipleFiles: return "一次请只复制一张图片。"
            }
        }
    }

    @MainActor static func read(_ board: NSPasteboard) throws -> ClipboardInput {
        if board.types?.contains(.fileURL) == true {
            let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly:true]) as? [URL] ?? []
            guard files.count <= 1 else { throw Failure.multipleFiles }
            guard let file = files.first, file.isFileURL,
                  UTType(filenameExtension:file.pathExtension)?.conforms(to:.image) == true else { throw Failure.unreadable }
            return .file(file)
        }
        let imageTypes = [NSPasteboard.PasteboardType.png, .tiff] + (board.types ?? []).filter {
            UTType($0.rawValue)?.conforms(to:.image) == true
        }
        if let type = board.availableType(from:imageTypes) {
            guard let data = board.data(forType:type), !data.isEmpty else { throw Failure.unreadable }
            return .image(data)
        }
        guard let value = board.string(forType:.string), !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        else { throw Failure.empty }
        return .text(value)
    }

    var isImage: Bool {
        if case .text = self { return false }
        return true
    }

    // Decode and recognize off the main actor. No image data enters the model request.
    func extract() async throws -> (String, CGImage?) {
        let source: CGImageSource?
        switch self {
        case .text(let text): return (text,nil)
        case .image(let bytes): source = CGImageSourceCreateWithData(bytes as CFData,nil)
        case .file(let url): source = CGImageSourceCreateWithURL(url as CFURL,nil)
        }
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:4096
        ]
        guard let source, let image = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary)
        else { throw Failure.unreadable }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans","zh-Hant","en-US"]
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage:image, options:[:]).perform([request])
        let observations = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        var rows = [[VNRecognizedTextObservation]]()
        for item in observations {
            let box = item.boundingBox
            if let last = rows.last?.first?.boundingBox,
               abs(last.midY - box.midY) < min(last.height,box.height) * 0.5 {
                rows[rows.count - 1].append(item)
            } else { rows.append([item]) }
        }
        let text = rows.map { row in
            row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator:" ")
        }.joined(separator:"\n").trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else { throw Failure.noText }
        return (text,image)
    }
}
