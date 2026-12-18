import AppKit
import EventKit

struct EventIdentity: Hashable {
    private let title: String
    private let start: Int
    private let end: Int

    private let allDay: Bool
    init(_ title: String, _ start: Date, _ end: Date, _ allDay:Bool = false) {
        self.allDay = allDay
        self.title = title.folding(options: [.caseInsensitive, .widthInsensitive],
                                   locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        self.start = Int(floor(start.timeIntervalSince1970 / 60))
        let cal = Calendar.current
        let boundary = allDay && end != cal.startOfDay(for:end)
            ? cal.date(byAdding:.day,value:1,to:cal.startOfDay(for:end))! : end
        self.end = Int(floor(boundary.timeIntervalSince1970 / 60))
    }
}

enum DuplicateCheck {
    case clear
    case unavailable
    case match(calendar: String, location: String?, count: Int)

    @MainActor func confirm(_ event: ParsedEvent) -> Bool {
        let alert = NSAlert()
        switch self {
        case .clear: return true
        case .unavailable:
            alert.messageText = "无法检查重复日程"
            alert.informativeText = "Tocal 只有写入权限。允许完全访问日历后，即可在添加前检查重复。"
        case let .match(calendar, location, count):
            alert.messageText = "这条日程可能已添加"
            var lines = ["「\(event.title)」", event.isAllDay ? event.dayLabel : "\(posix.string(from: event.start)) 至 \(posix.string(from: event.end))",
                         "已有日程所在日历：\(calendar)"]
            if let location, !location.isEmpty { lines.append("已有地点：\(location)") }
            if count > 1 { lines.append("共有 \(count) 条同名、同时段的日程。") }
            lines.append(event.recurrence == nil ? "仍然添加会保留两份日程。" : "仍然添加会创建一组新的重复日程。")
            alert.informativeText = lines.joined(separator: "\n")
        }
        alert.addButton(withTitle: "取消").keyEquivalent = "\r"
        alert.addButton(withTitle: "仍然添加")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }
}

extension CalendarWriter {
    func checkDuplicate(_ event: ParsedEvent) -> DuplicateCheck {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return .unavailable }
        let target = EventIdentity(event.title, event.start, event.end, event.isAllDay)
        let start = Date(timeIntervalSince1970: floor(event.start.timeIntervalSince1970 / 60) * 60)
        // Query one minute only. EventKit expands recurring occurrences in this window.
        let predicate = store.predicateForEvents(withStart: start, end: start.addingTimeInterval(60), calendars: nil)
        let hits = store.events(matching: predicate).filter { item in
            guard item.isAllDay == event.isAllDay, item.status != .canceled, let title = item.title,
                  let from = item.startDate, let to = item.endDate else { return false }
            return EventIdentity(title, from, to, item.isAllDay) == target
        }
        guard let first = hits.first else { return .clear }
        return .match(calendar: first.calendar.title, location: first.location, count: hits.count)
    }

    @MainActor func addCheckingDuplicates(_ event: ParsedEvent) throws -> EKEvent? {
        guard checkDuplicate(event).confirm(event) else { return nil }
        return try add(event)
    }
}
