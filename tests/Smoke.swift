import EventKit
import Foundation

@MainActor func smokeTest() async {
    let writer = TocalModel.shared.writer
    print("access before", EKEventStore.authorizationStatus(for: .event).rawValue)
    guard await writer.ensureAccess(), EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
        print("Full access required for readback")
        return
    }
    do {
        var sample = try LocalParser.parse("明天下午3点在3楼会议室开会")
        sample.title = "Tocal test " + UUID().uuidString
        let event = try writer.add(sample)
        let id = event.eventIdentifier!
        let check = writer.store.event(withIdentifier: id)
        let matches = check?.title == sample.title && check?.location == "3楼会议室" && check?.startDate == sample.start && check?.endDate == sample.end
        try writer.store.remove(event, span: .thisEvent)
        print("readback", matches, "removed", writer.store.event(withIdentifier: id) == nil)
    } catch { print(error) }
}
