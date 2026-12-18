import AppKit
import EventKit

@main @MainActor final class DuplicateSmoke: NSObject, NSApplicationDelegate {
    static var instance: DuplicateSmoke!
    static func main() {
        let app = NSApplication.shared
        instance = DuplicateSmoke()
        app.delegate = instance
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            do { try run() } catch { print("FAILED",error) }
            NSApp.terminate(nil)
        }
    }

    // Click only test-process dialogs. A timeout always cancels.
    func respond(_ title: String) -> Timer {
        let timer = Timer(timeInterval: 0.4, repeats: true) { timer in
            MainActor.assumeIsolated {
                guard let window = NSApp.modalWindow, let view = window.contentView else { return }
                func button(in view: NSView) -> NSButton? {
                    if let button = view as? NSButton, button.title == title { return button }
                    for child in view.subviews {
                        if let match = button(in: child) { return match }
                    }
                    return nil
                }
                timer.invalidate()
                if let match = button(in: view) {
                    print("Clicked",title)
                    match.performClick(nil)
                } else { NSApp.abortModal() }
            }
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        return timer
    }

    enum Failure: Error { case access, first, match, cancel, override, falsePositive, recurrence, cleanup }
    func run() throws {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw Failure.access }
        let writer = CalendarWriter()
        let title = "Tocal " + UUID().uuidString
        var e = try LocalParser.parse("明天下午三点开会")
        e.title = title
        e.location = "测试会议室"
        let store = EKEventStore()
        let pred = store.predicateForEvents(withStart:e.start.addingTimeInterval(-60),
            end:e.end.addingTimeInterval(172800), calendars:nil)
        func hits() -> [EKEvent] {
            store.reset()
            return store.events(matching:pred).filter { $0.title == title }
        }
        func cleanup() {
            for ev in hits() where !ev.hasRecurrenceRules || ev.startDate == e.start {
                do { try store.remove(ev, span:ev.hasRecurrenceRules ? .futureEvents : .thisEvent) }
                catch { print("Cleanup failed",error) }
            }
        }
        defer { cleanup(); print("Remaining", hits().count) }
        guard case .clear = writer.checkDuplicate(e), let first = try writer.addCheckingDuplicates(e) else { throw Failure.first }
        let id = first.eventIdentifier
        var changed = e
        changed.location = "另一间会议室"
        guard case .match(_,_,1) = writer.checkDuplicate(changed) else { throw Failure.match }
        let cancel = respond("取消")
        defer { cancel.invalidate() }
        guard try writer.addCheckingDuplicates(changed) == nil, !cancel.isValid,
              hits().count == 1, hits().first?.eventIdentifier == id else { throw Failure.cancel }
        let accept = respond("仍然添加")
        defer { accept.invalidate() }
        guard let second = try writer.addCheckingDuplicates(e), !accept.isValid,
              hits().count == 2, let receipt = UndoReceipt(second) else { throw Failure.override }
        try receipt.remove()
        guard hits().count == 1, hits().first?.eventIdentifier == id else { throw Failure.override }
        print("Original preserved after cancel and undo")
        changed.end = e.end.addingTimeInterval(60)
        guard case .clear = writer.checkDuplicate(changed) else { throw Failure.falsePositive }
        changed = e
        changed.title += " B"
        guard case .clear = writer.checkDuplicate(changed) else { throw Failure.falsePositive }
        cleanup()
        guard hits().isEmpty else { throw Failure.cleanup }
        var full = e
        full.setAllDay(true)
        let created = try writer.add(full)
        print("expected",full.start,full.end,"saved",created.isAllDay,created.startDate!,created.endDate!)
        for hit in hits() { print("readback",hit.isAllDay,hit.startDate!,hit.endDate!) }
        guard let actual = hits().first, actual.isAllDay, actual.startDate == full.start,
              actual.endDate == full.end.addingTimeInterval(-1), case .match(_,_,1) = writer.checkDuplicate(full),
              let receipt = UndoReceipt(created) else { throw Failure.match }
        var midnight = full
        midnight.isAllDay = false
        guard case .clear = writer.checkDuplicate(midnight) else { throw Failure.falsePositive }
        try receipt.remove()
        guard hits().isEmpty else { throw Failure.cleanup }
        print("All-day readback, duplicate and undo PASS")
        e.recurrence = "daily"
        try writer.add(e)
        var next = e
        next.reschedule(to:e.start.addingTimeInterval(86400))
        guard case .match(_,_,1) = writer.checkDuplicate(next) else { throw Failure.recurrence }
        print("Duplicate detection PASS including recurring occurrences")
    }
}
