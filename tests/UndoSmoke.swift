import EventKit
import UserNotifications
import Foundation

// Run only in the test build. Never remove an existing user event.
@MainActor func undoSmokeTest() async throws {
    let model = TocalModel.shared
    guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
        throw UndoReceipt.Failure.denied
    }
    let categories = await UNUserNotificationCenter.current().notificationCategories()
    print("Notification registered", categories.contains { category in
        category.identifier == "tocal.added" && category.actions.contains { $0.identifier == "tocal.undo" }
    })
    let title = "Tocal undo " + UUID().uuidString
    var ids: [String] = []
    let store = EKEventStore()
    func lookup(_ id: String) -> EKEvent? {
        store.reset()
        return store.event(withIdentifier: id)
    }
    defer {
        model.clearUndo()
        for id in ids {
            if let event = lookup(id), event.title == title {
                do { try store.remove(event, span: event.hasRecurrenceRules ? .futureEvents : .thisEvent) }
                catch { print("Cleanup failed",error) }
            }
        }
        print("Remaining test events",ids.filter { lookup($0) != nil }.count)
    }
    var e = try LocalParser.parse("明天下午3点在三楼会议室开会，提前30分钟提醒")
    e.title = title
    e.notes = "Original"
    let first = try model.writer.add(e)
    ids.append(first.eventIdentifier)
    model.remember(first)
    guard let old = model.undoReceipt else { throw UndoReceipt.Failure.missing }
    let second = try model.writer.add(e)
    ids.append(second.eventIdentifier)
    model.remember(second)
    guard let current = model.undoReceipt else { throw UndoReceipt.Failure.missing }
    model.undo(old.token)
    print("Stale action ignored",ids.allSatisfy { lookup($0) != nil } && model.undoReceipt?.token == current.token)
    try await Task.sleep(for: .seconds(12)) // Allow calendar sync to update server metadata.
    model.undo(current.token)
    print("Only latest removed",lookup(ids[1]) == nil && lookup(ids[0]) != nil && model.undoReceipt == nil)
    guard let original = lookup(ids[0]) else { throw UndoReceipt.Failure.missing }
    model.remember(original, now: .now.advanced(by:.seconds(-301)))
    try await Task.sleep(for:.milliseconds(150))
    print("Expiry",model.undoReceipt == nil && lookup(ids[0]) != nil)
    guard let item = lookup(ids[0]) else { throw UndoReceipt.Failure.missing }
    model.remember(item)
    item.notes = "Edited"
    try store.save(item,span:.thisEvent)
    if let receipt = model.undoReceipt { model.undo(receipt.token) }
    print("Edit protected",lookup(ids[0])?.notes == "Edited")
    e.recurrence = "daily"
    let repeating = try model.writer.add(e)
    ids.append(repeating.eventIdentifier)
    guard let series = UndoReceipt(repeating), series.series else { throw UndoReceipt.Failure.missing }
    try series.remove()
    print("Series removed",lookup(ids[2]) == nil)
}
