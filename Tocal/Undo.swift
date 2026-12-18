import AppKit
import EventKit
import UserNotifications

// Only retain an in-memory receipt for the last successful save.
struct UndoReceipt {
    static let lifetime: Duration = .seconds(300)
    let token = UUID().uuidString
    let deadline: ContinuousClock.Instant
    let eventID: String
    let itemID: String
    let calendarID: String
    let title: String
    let start: Date
    let end: Date
    // iCloud can advance lastModifiedDate without changing any user content.
    let url: URL?
    let availability: EKEventAvailability
    let rules: [Rule]
    struct Rule: Equatable {
        let frequency: EKRecurrenceFrequency
        let interval: Int
        let weekdays: [Int]
        let days: [Int]
        let months: [Int]
        let end: Date?
        let count: Int
        let extraRestrictions: Bool

        init(_ rule: EKRecurrenceRule) {
            frequency = rule.frequency
            interval = rule.interval
            weekdays = rule.daysOfTheWeek?.map { $0.weekNumber * 10 + $0.dayOfTheWeek.rawValue }.sorted() ?? []
            days = rule.daysOfTheMonth?.map { $0.intValue }.sorted() ?? []
            months = rule.monthsOfTheYear?.map { $0.intValue }.sorted() ?? []
            end = rule.recurrenceEnd?.endDate
            count = rule.recurrenceEnd?.occurrenceCount ?? 0
            extraRestrictions = !(rule.weeksOfTheYear ?? []).isEmpty || !(rule.daysOfTheYear ?? []).isEmpty || !(rule.setPositions ?? []).isEmpty
        }
    }
    let notes: String?
    let location: String?
    let allDay: Bool
    let series: Bool
    let alarms: [TimeInterval]

    init?(_ event: EKEvent, now: ContinuousClock.Instant = .now) {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess,
              let id = event.eventIdentifier, !id.isEmpty,
              let calendar = event.calendar else { return nil }
        deadline = now.advanced(by: Self.lifetime)
        eventID = id
        itemID = event.calendarItemIdentifier
        calendarID = calendar.calendarIdentifier
        title = event.title
        allDay = event.isAllDay
        start = event.startDate
        end = event.endDate
        url = event.url
        availability = event.availability
        rules = event.recurrenceRules?.map(Rule.init) ?? []
        notes = event.notes
        location = event.location
        series = event.hasRecurrenceRules
        alarms = event.alarms?.map(\.relativeOffset).sorted() ?? []
    }

    enum Failure: String, LocalizedError {
        case expired = "撤销已过期，未删除日程。"
        case denied = "撤销需要日历完全访问权限。"
        case missing = "找不到原日程，可能已删除或移动。"
        case changed = "日程已更改，未删除。请在日历中核对。"
        var errorDescription: String? { rawValue }
    }

    func remove() throws {
        let store = EKEventStore()
        try stageRemoval(in: store)
        try store.commit()
    }

    func stageRemoval(in store: EKEventStore) throws {
        guard ContinuousClock.now < deadline else { throw Failure.expired }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw Failure.denied }
        // Read a fresh copy after any confirmation dialog. Never match by title alone.
        guard let event = store.event(withIdentifier: eventID) else { throw Failure.missing }
        guard event.calendarItemIdentifier == itemID, event.calendar.calendarIdentifier == calendarID,
              event.title == title, event.startDate == start, event.endDate == end,
              event.url == url, event.availability == availability,
              (event.recurrenceRules?.map(Rule.init) ?? []) == rules,
              (event.alarms ?? []).allSatisfy({ $0.absoluteDate == nil && $0.structuredLocation == nil }),
              event.location == location, event.notes == notes,
              event.hasRecurrenceRules == series, !event.isDetached, !event.hasAttendees,
              event.isAllDay == allDay, (event.alarms?.map(\.relativeOffset).sorted() ?? []) == alarms
        else { throw Failure.changed }
        try store.remove(event, span: series ? .futureEvents : .thisEvent, commit: false)
    }
}

struct UndoGroup {
    let items: [UndoReceipt]
    var token: String { items[0].token }
    var deadline: ContinuousClock.Instant { items[0].deadline }
    var series: Bool { items.contains(where: { $0.series }) }
    var title: String { items.count == 1 ? items[0].title : "本次添加的 \(items.count) 条日程" }

    init?(_ events: [EKEvent], now: ContinuousClock.Instant = .now) {
        items = events.compactMap { UndoReceipt($0, now: now) }
        guard !items.isEmpty, items.count == events.count else { return nil }
    }

    func remove() throws {
        let store = EKEventStore()
        defer { store.reset() }
        for item in items { try item.stageRemoval(in: store) }
        try store.commit()
    }
}

extension TocalModel {
    func remember(_ saved: EKEvent, now: ContinuousClock.Instant = .now) {
        remember([saved], now: now)
    }

    func remember(_ saved: [EKEvent], now: ContinuousClock.Instant = .now) {
        clearUndo()
        guard let receipt = UndoGroup(saved, now: now) else { return }
        undoReceipt = receipt
        undoExpiry = Task { [weak self] in
            do { try await Task.sleep(until: receipt.deadline, clock: .continuous) }
            catch { return }
            if self?.undoReceipt?.token == receipt.token { self?.clearUndo() }
        }
    }

    func clearUndo() {
        undoExpiry?.cancel()
        undoExpiry = nil
        if let token = undoReceipt?.token {
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [token])
            center.removeDeliveredNotifications(withIdentifiers: [token])
        }
        undoReceipt = nil
    }

    func undo(_ token: String) {
        guard let receipt = undoReceipt, receipt.token == token else {
            notify(title: "无法撤销", body: "仅可在 5 分钟内撤销本次运行中最近添加的日程。")
            return
        }
        guard !busy else {
            notify(title: "请稍后再试", body: "请先完成当前操作，再从菜单栏撤销。")
            return
        }
        busy = true
        defer { busy = false }
        if receipt.series || receipt.items.count > 1 {
            let alert = NSAlert()
            alert.messageText = receipt.items.count > 1 ? "撤销本次批量添加？" : "撤销整组重复日程？"
            let summary = receipt.items.prefix(4).map { ($0.allDay ? dateOnly.string(from:$0.start) + " 全天" : posix.string(from:$0.start)) + "  " + $0.title }.joined(separator:"\n")
            alert.informativeText = summary + (receipt.items.count > 4 ? "\n共 \(receipt.items.count) 条日程" : "")
                + (receipt.series ? "\n包含整组重复日程。" : "")
            alert.addButton(withTitle: "取消")
            alert.addButton(withTitle: "撤销整组").hasDestructiveAction = true
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        do {
            try receipt.remove()
            clearUndo()
            lastStatus = "已撤销 · " + receipt.title
            notify(title: "已撤销添加", body: receipt.title)
        } catch {
            if let failure = error as? UndoReceipt.Failure, failure != .denied { clearUndo() }
            lastStatus = error.localizedDescription
            notify(title: "未能撤销", body: lastStatus)
        }
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    func setupNotifications() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let undo = UNNotificationAction(identifier: "tocal.undo", title: "撤销添加",
                                        options: [.foreground, .authenticationRequired])
        center.setNotificationCategories([UNNotificationCategory(identifier: "tocal.added",
            actions: [undo], intentIdentifiers: [], options: [])])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == "tocal.undo",
              response.notification.request.content.categoryIdentifier == "tocal.added" else { return }
        let token = response.notification.request.identifier
        await MainActor.run { TocalModel.shared.undo(token) }
    }
}
