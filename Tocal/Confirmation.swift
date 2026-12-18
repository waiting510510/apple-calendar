import SwiftUI
import AppKit

enum ReminderOptions {
    static let minutes = [0,5,10,15,30,60,120,1440]

    static func label(_ minutes: Int) -> String {
        switch minutes {
        case 0: return "开始时"
        case 1440: return "提前 1 天"
        case 60,120: return "提前 \(minutes / 60) 小时"
        default: return "提前 \(minutes) 分钟"
        }
    }
}

enum ConfirmationMode: String, CaseIterable {
    case quick, smart, always

    var label: String {
        switch self {
        case .quick: return "极速"
        case .smart: return "智能确认"
        case .always: return "每次确认"
        }
    }

    var hint: String {
        switch self {
        case .quick: return "解析成功后直接添加，缺少日期时仍需补全。"
        case .smart: return "信息明确时直接添加，有疑问时先核对。"
        case .always: return "每次添加前都可以查看和修改日程。"
        }
    }

    func reason(for event: ParsedEvent, source: String, now: Date = Date()) -> String? {
        func matches(_ pattern: String) -> Bool {
            source.range(of: pattern, options: .regularExpression) != nil
        }
        guard matches(#"今天|明天|后天|昨天|今日|明日|次日|每天|每日|每月|周[一二三四五六日天]|(?:星期|礼拜)[一二三四五六日天]|[0-9]{1,2}月[0-9]{1,2}|[0-9]{1,2}[-/][0-9]{1,2}"#) else {
            return "日期不明确，请核对开始和结束日期。"
        }
        if event.isAllDay { return "全天日程，请核对日期和提醒。" }
        let offsets = ["今天":0, "今日":0, "明天":1, "明日":1, "后天":2]
        let days = Set(offsets.compactMap { source.contains($0.key) ? $0.value : nil })
        if LocalParser.match(LocalParser.writtenDate,source) == nil, days.count == 1, let offset = days.first,
           let expected = Calendar.current.date(byAdding:.day,value:offset,to:now),
           !Calendar.current.isDate(event.start,inSameDayAs:expected) {
            return "识别日期与原文不一致，请核对后再添加。"
        }
        if self == .quick { return nil }
        if event.start < now { return "开始时间已过，请核对日期和时间。" }
        if matches(#"待定|暂定|大概|左右|可能|或者|另行通知|再定|前后|大约"#) {
            return "原文中的安排尚未确定，请核对时间。"
        }
        if !matches(#"[0-9零〇一二两三四五六七八九十]+(?:点|时|[:：][0-9]{2})"#) {
            return "原文没有具体时刻，请选择开始和结束时间。"
        }
        if !matches(#"凌晨|上午|中午|下午|傍晚|晚上|夜里|早上|早晨|晚间|(?:[01]?[0-9]|2[0-3])[:：][0-9]{2}|(?:1[3-9]|2[0-3])[点时]|[AaPp][Mm]"#) {
            return "上午或下午不明确，请核对时间。"
        }
        if event.uncertain { return "部分信息需要核对，请确认后添加。" }
        if event.recurrence != nil { return "这是重复日程，请核对重复规则。" }
        return self == .always ? "核对日程后添加到日历。" : nil
    }
}

extension ParsedEvent {
    var lastDay: Date { Calendar.current.date(byAdding:.day,value:-1,to:end)! }
    var dayLabel: String {
        let from = dateOnly.string(from:start), to = dateOnly.string(from:lastDay)
        return (from == to ? from : from + " – " + to) + " · 全天"
    }

    mutating func setAllDay(_ value: Bool) {
        guard value != isAllDay else { return }
        let cal = Calendar.current
        isAllDay = value
        if value {
            start = cal.startOfDay(for:start)
            let day = cal.startOfDay(for:end)
            end = day == end && day > start ? day : cal.date(byAdding:.day,value:1,to:day)!
        } else {
            start = cal.date(bySettingHour:9,minute:0,second:0,of:start)!
            end = cal.date(bySettingHour:10,minute:0,second:0,of:lastDay)!
        }
    }

    var reminderDate: Date? {
        guard let minutes = reminderMinutes, !suppressReminder else { return nil }
        return start.addingTimeInterval(-TimeInterval(minutes) * 60)
    }

    // Only a manual conversion preserves the alarm shown on the timed preview.
    mutating func switchPreviewDay(_ value: Bool, prior: ParsedEvent?) {
        guard value != isAllDay else { return }
        let alarm = reminderDate
        setAllDay(value)
        if !value, let prior {
            let cal = Calendar.current
            func restore(_ time: Date, on day: Date) -> Date {
                let parts = cal.dateComponents([.hour,.minute], from:time)
                return cal.date(bySettingHour:parts.hour!,minute:parts.minute!,second:0,of:day) ?? day
            }
            start = restore(prior.start, on:start)
            end = restore(prior.end, on:end)
            if end <= start || prior.end == cal.startOfDay(for:prior.end) {
                end = cal.date(byAdding:.day,value:1,to:end)!
            }
        }
        if let alarm, value || prior != nil || (reminderMinutes ?? 0) < 0 {
            reminderMinutes = Int((start.timeIntervalSince(alarm) / 60).rounded())
        }
    }

    var validationMessage: String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "请填写日程标题" }
        if end <= start { return "结束时间必须晚于开始时间" }
        return nil
    }

    mutating func reschedule(to date: Date) {
        let duration = end.timeIntervalSince(start)
        if isAllDay {
            let cal = Calendar.current
            let days = cal.dateComponents([.day],from:start,to:end).day ?? 1
            start = cal.startOfDay(for:date)
            end = cal.date(byAdding:.day,value:max(1,days),to:start)!
        } else {
            start = date
            end = date.addingTimeInterval(duration)
        }
        if recurrence == "weekly" { weekday = Calendar.current.component(.weekday, from: date) }
        if recurrence == "monthly" { monthDay = Calendar.current.component(.day, from: date) }
    }
}

@MainActor final class EventReview: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var continuation: CheckedContinuation<[ParsedEvent]?, Never>?

    private var revisedSource: String?

    func takeRevision() -> String? {
        defer { revisedSource = nil }
        return revisedSource
    }

    func revise(_ text: String) {
        revisedSource = text
        finish(nil)
    }

    func editSource(_ source: String, image: CGImage?) async -> String? {
        _ = await show(title: "编辑原文") {
            SourceEditor(source: source, image: image, submit: "识别日程", back: "取消",
                         cancel: { self.finish(nil) }, recognize: self.revise)
                .frame(width: 470, height: 420)
        }
        return takeRevision()
    }

    func bringForward() {
        guard let window else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func present(_ event: ParsedEvent, reason: String, source: String, image: CGImage? = nil) async -> ParsedEvent? {
        let result = await show(title: "确认日程") {
            EventReviewView(event: event, reason: reason, source: source, image: image, revise: revise) { [weak self] edited in
                self?.finish(edited.map { [$0] })
            }
        }
        return result?.first
    }

    func show<Content: View>(title: String, @ViewBuilder content: () -> Content) async -> [ParsedEvent]? {
        guard continuation == nil else { bringForward(); return nil }
        revisedSource = nil
        let view = content()
        return await withCheckedContinuation { pending in
            continuation = pending
            let panel = NSWindow(contentViewController: NSHostingController(rootView: view))
            panel.title = title
            panel.styleMask = [.titled, .closable]
            panel.isReleasedWhenClosed = false
            panel.delegate = self
            panel.center()
            window = panel
            bringForward()
        }
    }

    func finish(_ result: [ParsedEvent]?) {
        guard let pending = continuation else { return }
        continuation = nil
        window?.delegate = nil
        window?.orderOut(nil)
        window = nil
        pending.resume(returning: result)
    }

    func windowWillClose(_ notification: Notification) { finish(nil) }
}

struct EventReviewView: View {
    @State var event: ParsedEvent
    @State private var timed: ParsedEvent?
    @State private var showingSource = false
    let reason: String
    let source: String
    var image: CGImage? = nil
    var saveTitle = "添加到日历"
    var revise: (String) -> Void = { _ in }
    let finish: (ParsedEvent?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showingSource {
                SourceEditor(source: source, image: image, submit: "重新识别", back: "返回编辑",
                             cancel: { showingSource = false }, recognize: revise)
            } else {
                Label(reason, systemImage: "calendar.badge.clock")
                    .font(.headline).padding(.horizontal, 20).padding(.top, 16)
                Form {
                    Section {
                        TextField("标题", text: $event.title)
                        Toggle("全天", isOn:Binding(get:{event.isAllDay},set:{ value in
                            if value { timed = event }
                            event.switchPreviewDay(value, prior: timed)
                        })).toggleStyle(.switch)
                        DatePicker("开始", selection: Binding(get: { event.start }, set: { event.reschedule(to: $0) }),
                                   displayedComponents:event.isAllDay ? [.date] : [.date,.hourAndMinute])
                        if event.isAllDay {
                            DatePicker("结束（含当天）", selection:Binding(get:{event.lastDay},set:{ day in
                                let cal = Calendar.current
                                event.end = cal.date(byAdding:.day,value:1,to:cal.startOfDay(for:day))!
                            }), in:event.start..., displayedComponents:.date)
                        } else { DatePicker("结束", selection: $event.end) }
                        TextField("地点", text: $event.location, prompt: Text("可选"))
                        TextField("备注", text: $event.notes, prompt: Text("可选"), axis: .vertical).lineLimit(1...4)
                    }
                    Section {
                        Picker("提醒", selection: Binding<Int?>(get: { event.reminderMinutes }, set: { n in
                            event.suppressReminder = n == nil
                            event.reminderMinutes = n
                        })) {
                            Text("不提醒").tag(nil as Int?)
                            ForEach(Array(Set(ReminderOptions.minutes + [event.reminderMinutes ?? 0])).sorted(), id: \.self) { n in
                                Text(n < 0 ? "保留原提醒时间" : ReminderOptions.label(n)).tag(Optional(n))
                            }
                        }
                        if let alarm = event.reminderDate {
                            Text("提醒时间  " + posix.string(from: alarm)).font(.caption).foregroundStyle(.secondary)
                        }
                        Picker("重复", selection: Binding(get: { event.recurrence ?? "none" }, set: { value in
                            event.recurrence = value == "none" ? nil : value
                            event.weekday = nil; event.monthDay = nil
                            event.reschedule(to: event.start)
                        })) {
                            Text("不重复").tag("none")
                            Text("每天").tag("daily")
                            Text("每周").tag("weekly")
                            Text("每月").tag("monthly")
                            Text("每年").tag("yearly")
                        }
                    }
                }.formStyle(.grouped)
                Divider()
                HStack {
                    Button(image == nil ? "编辑原文" : "编辑截图文字", systemImage: image == nil ? "doc.text" : "photo") { showingSource = true }
                    Text(event.validationMessage ?? "").font(.caption).foregroundStyle(.red)
                    Spacer()
                    Button("取消") { finish(nil) }.keyboardShortcut(.cancelAction)
                    Button(saveTitle) { finish(event) }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                        .disabled(event.validationMessage != nil)
                }.padding(16)
            }
        }.frame(width: 450, height: 540)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct SourceEditor: View {
    @State private var draft: String
    @State private var preview = false
    let image: CGImage?
    let submit: String
    let back: String
    let cancel: () -> Void
    let recognize: (String) -> Void

    init(source: String, image: CGImage?, submit: String, back: String,
         cancel: @escaping () -> Void, recognize: @escaping (String) -> Void) {
        _draft = State(initialValue: source)
        self.image = image
        self.submit = submit
        self.back = back
        self.cancel = cancel
        self.recognize = recognize
    }

    static func cleaned(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("编辑原文", systemImage: "square.and.pencil").font(.headline)
                Spacer()
                if image != nil {
                    Button(preview ? "返回文字" : "查看截图") { preview.toggle() }
                }
            }
            if preview, let image {
                ScrollView { Image(decorative: image, scale: 1).resizable().scaledToFit() }
            } else {
                TextEditor(text: $draft).font(.body).padding(10)
                    .scrollContentBackground(.hidden)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.quaternary))
                    .accessibilityLabel("日程原文")
            }
            Text("将用这段文字重新生成全部日程，确认后才会写入日历。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(back, action: cancel).keyboardShortcut(.cancelAction)
                Spacer()
                Button(submit) { recognize(Self.cleaned(draft)) }
                    .buttonStyle(.borderedProminent).keyboardShortcut("r", modifiers: .command)
                    .disabled(preview || Self.cleaned(draft).isEmpty)
            }
        }.padding(18)
    }
}
