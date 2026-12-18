import AppKit
import EventKit

// Signed local integration test, using only synthetic input and UUID-tagged events.
@main @MainActor final class BatchSmoke: NSObject, NSApplicationDelegate {
    static var instance: BatchSmoke!
    static func main() {
        let app = NSApplication.shared
        instance = BatchSmoke()
        app.delegate = instance
        app.setActivationPolicy(.accessory)
        app.run()
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            do { try await run() } catch { print("FAILED",error) }
            NSApp.terminate(nil)
        }
    }
    enum Failure: Error { case config, parsing, selection, saving, protection, undo }
    func run() async throws {
        guard EKEventStore.authorizationStatus(for:.event) == .fullAccess else { throw Failure.config }
        let base = Provider.find("deepseek").base
        let source = "明天上午10点在三楼会议室开组会，提前15分钟提醒；明天下午两点半在办公室见导师，请带论文初稿；后天晚上七点在餐厅聚餐。"
        let events = try await LLMParser.parse(source,baseURL:base,model:"deepseek-flash",apiKey:Credentials.read(base))
        for e in events { print(e.title,posix.string(from:e.start),e.location,e.notes,e.reminderMinutes ?? -1) }
        guard events.count == 3,events[0].reminderMinutes == 15,events[1].notes.contains("初稿"),
              events.allSatisfy({$0.recurrence == nil}) else { throw Failure.parsing }
        let writer = CalendarWriter()
        let review = EventReview()
        let rows = BatchRow.prepare(events, writer:writer)
        Task { @MainActor in
            try? await Task.sleep(for:.milliseconds(700))
            guard let window = NSApp.windows.first(where:{$0.title == "批量添加日程"}), let view = window.contentView else { review.finish(nil);return }
            if let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:rep)
                try? rep.representation(using:.png,properties:[:])?.write(to:Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("batch.png"))
            }
            review.finish(nil)
        }
        let result = await review.show(title:"批量添加日程") {
            BatchReview(rows:rows,writer:writer,source:source) { review.finish($0) }
        }
        guard result == nil else { throw Failure.selection }
        let marker = "Tocal " + UUID().uuidString
        var samples = events
        for i in samples.indices {
            samples[i].title = marker + String(i)
            samples[i].reminderMinutes = nil
        }
        let reader = EKEventStore()
        var saved: [EKEvent] = []
        func read(_ event:EKEvent) -> EKEvent? {
            reader.reset()
            guard let id = event.eventIdentifier else { return nil }
            return reader.event(withIdentifier:id)
        }
        defer {
            for item in saved {
                if let existing = read(item), existing.title.hasPrefix(marker) {
                    do { try reader.remove(existing,span:.thisEvent) }
                    catch { print("Cleanup failed",error) }
                }
            }
            print("Remaining",saved.filter{read($0) != nil}.count)
        }
        let original = try writer.add(samples[0])
        saved.append(original)
        let prepared = BatchRow.prepare(samples+[samples[2]],writer:writer)
        guard prepared.map(\.selected) == [false,true,true,false] else { throw Failure.selection }
        var selected = prepared.filter(\.selected).map(\.event)
        selected[0].location = "Edited"
        let added = try writer.saveBatch(selected)
        saved += added
        guard added.count == 2,read(added[0])?.location == "Edited",read(added[1]) != nil,
              let undo = UndoGroup(added) else { throw Failure.saving }
        try undo.remove()
        guard added.allSatisfy({read($0) == nil}),read(original) != nil else { throw Failure.undo }
        print("Selection, edited save and batch undo PASS")
        let again = try writer.saveBatch(selected)
        saved += again
        guard again.count == 2, let protected = UndoGroup(again),let last = read(again[1]) else { throw Failure.saving }
        last.notes = "Edited afterwards"
        try reader.save(last,span:.thisEvent)
        do { try protected.remove();throw Failure.protection } catch UndoReceipt.Failure.changed {}
        guard again.allSatisfy({read($0) != nil}) else { throw Failure.protection }
        print("Edit protection PASS")
    }
}
