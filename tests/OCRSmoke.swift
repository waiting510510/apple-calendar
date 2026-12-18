import AppKit

// Launch a signed build with -D OCR_SMOKE. Uses its own pasteboard and synthetic fixtures.
@main @MainActor final class OCRSmoke: NSObject, NSApplicationDelegate {
    static var instance: OCRSmoke!
    static func main() {
        let app = NSApplication.shared
        instance = OCRSmoke()
        app.delegate = instance
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification:Notification) {
        Task {
            do { try await test() } catch { print("FAILED", error.localizedDescription) }
            NSApp.terminate(nil)
        }
    }

    enum Failure: Error { case image, parsing, empty, text, selection }
    func fixture(_ lines: [String]) throws -> NSBitmapImageRep {
        let image = NSImage(size:NSSize(width:850,height:240))
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin:.zero,size:image.size).fill()
        for (i,line) in lines.enumerated() {
            (line as NSString).draw(at:NSPoint(x:30,y:170-55*i),withAttributes:[
                .foregroundColor:NSColor.black,.font:NSFont.systemFont(ofSize:27,weight:.medium)
            ])
        }
        image.unlockFocus()
        guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data:data) else { throw Failure.image }
        return bitmap
    }

    let review = EventReview()
    func test() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("普通文本",forType:.string)
        guard case .text("普通文本") = try ClipboardInput.read(board) else { throw Failure.text }
        board.clearContents()
        board.setData(try fixture([]).tiffRepresentation,forType:.tiff)
        do { _ = try await ClipboardInput.read(board).extract(); throw Failure.empty }
        catch ClipboardInput.Failure.noText { print("Text and blank image PASS") }
        let first = "明天下午3点在三楼会议室开会，提前15分钟提醒"
        let bitmap = try fixture([first])
        board.clearContents()
        board.setData(bitmap.tiffRepresentation,forType:.tiff)
        let (line, singleImage) = try await ClipboardInput.read(board).extract()
        print("TIFF",line)
        let single = try LocalParser.parseEvents(line)
        guard single.count == 1, singleImage != nil, single[0].reminderMinutes == 15,
              Calendar.current.component(.hour,from:single[0].start) == 15 else { throw Failure.parsing }
        let batch = try fixture(["会议安排",first,"后天上午10点在图书馆见导师，请带论文初稿"])
        guard let png = batch.representation(using:.png,properties:[:]) else { throw Failure.image }
        let folder = Bundle.main.bundleURL.deletingLastPathComponent()
        let file = folder.appendingPathComponent("schedule.png")
        try png.write(to:file)
        board.clearContents()
        board.writeObjects([file as NSURL])
        guard case .file = try ClipboardInput.read(board) else { throw Failure.image }
        board.clearContents()
        board.setData(png,forType:.png)
        board.setString("不要解析此占位文本",forType:.string)
        let (text,picture) = try await ClipboardInput.read(board).extract()
        print("PNG",text)
        guard let picture, text.contains("导师") else {throw Failure.image}
        let base = Provider.find("deepseek").base
        let events = try await LLMParser.parse(text,baseURL:base,model:"deepseek-flash",apiKey:Credentials.read(base))
        for e in events { print(e.title, posix.string(from:e.start), e.location, e.notes, e.reminderMinutes ?? -1) }
        guard events.count == 2,events[0].reminderMinutes == 15,events[1].notes.contains("初稿") else { throw Failure.parsing }
        let writer = CalendarWriter()
        let rows = events.map{BatchRow(event:$0)}
        Task { @MainActor in
            try? await Task.sleep(for:.milliseconds(700))
            guard let w = NSApp.windows.first(where:{$0.title=="截图测试"}) else {review.finish(nil);return}
            @MainActor func click(_ x:Double,_ y:Double,_ label:String) async {
                for t in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                    let ev = NSEvent.mouseEvent(with:t,location:NSPoint(x:x,y:y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                    NSApp.postEvent(ev,atStart:false)
                }
                try? await Task.sleep(for:.milliseconds(450))
                if let view = w.contentView,let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                    view.cacheDisplay(in:view.bounds,to:rep)
                    try? rep.representation(using:.png,properties:[:])?.write(to:folder.appendingPathComponent(label+".png"))
                }
            }
            await click(65,27,"image")
            await click(275,450,"ocr")
            await click(65,27,"results")
            review.finish(nil)
        }
        let result = await review.show(title:"截图测试") {
            BatchReview(rows:rows,writer:writer,source:text,image:picture) { self.review.finish($0) }
        }
        guard result == nil else {throw Failure.selection}
        print("OCR PASS")
    }
}
