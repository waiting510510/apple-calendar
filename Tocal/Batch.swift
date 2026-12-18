import SwiftUI
import EventKit

extension LocalParser {
    static func parseEvents(_ text: String) throws -> [ParsedEvent] {
        let date = #"(?:大后天|后天|明天|今天|昨天|(?:下|上)?个?(?:周|星期|礼拜)[一二三四五六日天]|(?:20[0-9]{2}[-/年])?[0-9]{1,2}月[0-9]{1,2}[日号]|20[0-9]{2}[-/][0-9]{1,2}[-/][0-9]{1,2})"#
        let time = #"(?:上午|下午|中午|晚上|早上|凌晨|傍晚)?\s*[0-9零一二两三四五六七八九十]+(?:点|:[0-9]{2})"#
        let parts = text.components(separatedBy: CharacterSet(charactersIn:"，,。；;\n"))
        var chunks: [String] = []
        var currentDate = ""
        for raw in parts {
            let part = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !part.isEmpty else { continue }
            let explicit = part.range(of:writtenDate,options:.regularExpression) ?? part.range(of:date, options:.regularExpression)
            if let last = chunks.last, match(time,last) == nil,
               (match(writtenDate,part) != nil && match(relativeWord,last) != nil ||
                match(writtenDate,last) != nil && match(relativeWord,part) != nil),
               [last,part].contains(where:{ $0.replacingOccurrences(of:writtenDate,with:"",options:.regularExpression).replacingOccurrences(of:relativeWord,with:"",options:.regularExpression).trimmingCharacters(in:.whitespaces).isEmpty }) {
                chunks[chunks.count-1] += part
                currentDate = try explicitDate(last+part,now:Date())?.span ?? currentDate
                continue
            }
            let timed = match(time, part) != nil
            let hasTime = chunks.last.map { match(time, $0) != nil } ?? false
            if chunks.count == 1, explicit != nil, !hasTime, currentDate.isEmpty,
               chunks[0].hasSuffix("：") || chunks[0].hasSuffix(":") {
                chunks.removeAll()
            }
            if chunks.isEmpty || explicit != nil || (timed && hasTime) {
                if let range = explicit { currentDate = String(part[range]) }
                chunks.append((explicit == nil && timed ? currentDate : "") + part)
            } else { chunks[chunks.count-1] += "，" + part }
        }
        if chunks.count < 2 { return [try parse(text)] }
        if let first = chunks.first, match(date, first) == nil, match(time, first) == nil,
           !first.contains("每") {
            chunks.removeFirst()
            if !["会议安排","日程安排","会议通知","活动安排","课程表"].contains(first) {
                chunks[0] = first + "，" + chunks[0]
            }
        }
        return try chunks.map(parse)
    }
}

struct BatchRow: Identifiable {
    let id = UUID()
    var event: ParsedEvent
    var selected = true
    var warning: String?
    var identity: EventIdentity { EventIdentity(event.title,event.start,event.end,event.isAllDay) }

    @MainActor static func prepare(_ events: [ParsedEvent], writer: CalendarWriter) -> [BatchRow] {
        var rows = [BatchRow]()
        for event in events {
            var row = BatchRow(event: event)
            row.check(writer, otherRows: rows)
            rows.append(row)
        }
        return rows
    }

    @MainActor mutating func check(_ writer: CalendarWriter, otherRows: [BatchRow]) {
        warning = nil
        if otherRows.contains(where: { $0.id != id && $0.identity == identity }) {
            warning = "本批重复"
        } else if case .match = writer.checkDuplicate(event) {
            warning = "日历中已有"
        }
        if warning != nil { selected = false }
    }
}

extension CalendarWriter {
    @MainActor func saveBatch(_ events: [ParsedEvent]) throws -> [EKEvent] {
        guard !events.isEmpty else { return [] }
        var checkedAccess = false
        for event in events {
            guard event.validationMessage == nil else { throw ParseError.invalidDate }
            let result = checkDuplicate(event)
            if case .unavailable = result {
                if checkedAccess { continue }
                checkedAccess = true
            }
            guard result.confirm(event) else { return [] }
        }
        do {
            let saved = try events.map { try add($0, commit: false) }
            try store.commit()
            return saved
        } catch {
            store.reset()
            throw error
        }
    }
}

extension TocalModel {
    func addBatch(_ events: [ParsedEvent], source: String, image: CGImage? = nil) async throws {
        guard await writer.ensureAccess() else {
            lastStatus = "请在系统设置中允许 Tocal 访问日历"
            notify(title: "无法添加", body: lastStatus)
            return
        }
        let rows = BatchRow.prepare(events,writer:writer)
        lastStatus = "等待确认 · 共 \(events.count) 条日程"
        let chosen = await review.show(title: "批量添加日程") {
            BatchReview(rows:rows, writer:writer, source:source, image:image, revise: review.revise) { [weak self] result in
                self?.review.finish(result)
            }
        }
        guard let chosen, !chosen.isEmpty else { lastStatus = "已取消添加"; return }
        let saved = try writer.saveBatch(chosen)
        guard !saved.isEmpty else { lastStatus = "已取消添加"; return }
        remember(saved)
        lastStatus = "已添加 \(saved.count) 条日程"
        notify(title:lastStatus,body:chosen.prefix(3).map(\.title).joined(separator:" · "),token:undoReceipt?.token)
    }
}

struct BatchReview: View {
    @State var rows: [BatchRow]
    let writer: CalendarWriter
    let source: String
    var image: CGImage? = nil
    var revise: (String) -> Void = { _ in }
    let finish: ([ParsedEvent]?) -> Void
    @State private var editing: Int?
    @State private var showingSource = false
    private var chosen: [ParsedEvent] { rows.filter(\.selected).map(\.event) }
    private var repeated: Bool {
        let keys = chosen.map { EventIdentity($0.title,$0.start,$0.end,$0.isAllDay) }
        return Set(keys).count < keys.count
    }

    var body: some View {
        VStack(spacing: 0) {
            if let index = editing {
                EventReviewView(event:rows[index].event,reason:"编辑第 \(index+1) 条日程",source:source,image:image,saveTitle:"保存修改",revise:revise) { event in
                    if let event {
                        var row = rows[index]
                        row.event = event
                        if row.warning != nil { row.selected = true }
                        row.check(writer, otherRows: rows)
                        rows[index] = row
                        for i in rows.indices where rows[i].warning == "本批重复" && i != index {
                            var other = rows[i]
                            other.check(writer, otherRows: rows)
                            rows[i] = other
                        }
                    }
                    editing = nil
                }.id(index)
            } else if showingSource {
                SourceEditor(source: source, image: image, submit: "重新识别", back: "返回清单",
                             cancel: { showingSource = false }, recognize: revise)
            } else {
                HStack {
                    Label("识别到 \(rows.count) 条日程",systemImage:"calendar").font(.headline)
                    Spacer()
                    Button(chosen.isEmpty ? "全选非重复项" : "取消全选") {
                        let select = chosen.isEmpty
                        for i in rows.indices { rows[i].selected = select && rows[i].warning == nil }
                    }.buttonStyle(.link)
                }.padding()
                Divider()
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(rows.indices, id:\.self) { i in
                            rowView(i)
                            Divider()
                        }
                    }
                }
                if repeated { Text("有相同的日程，请取消勾选其中一条或修改时间。").foregroundStyle(.orange).font(.caption).padding(8) }
                Divider()
                HStack {
                    Button(image == nil ? "编辑原文" : "编辑截图文字",systemImage:image == nil ? "doc.text" : "photo") { showingSource = true }
                    Spacer()
                    Button("取消") { finish(nil) }.keyboardShortcut(.cancelAction)
                    Button("添加 \(chosen.count) 条") { finish(chosen) }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                        .disabled(chosen.isEmpty || repeated)
                }.padding()
            }
        }.frame(width:450,height:480).background(Color(nsColor:.windowBackgroundColor))
    }

    private func rowView(_ i:Int) -> some View {
        let row = rows[i]
        let e = row.event
        let end = Calendar.current.isDate(e.start,inSameDayAs:e.end) ? String(posix.string(from:e.end).suffix(5)) : posix.string(from:e.end)
        return HStack(spacing:12) {
            Toggle(e.title,isOn:$rows[i].selected).labelsHidden().toggleStyle(.checkbox)
            VStack(alignment:.leading,spacing:5) {
                Text(e.title).font(.headline).lineLimit(2)
                Text(e.isAllDay ? e.dayLabel : posix.string(from:e.start) + " – " + end).monospacedDigit()
                if !e.location.isEmpty { Text(e.location).lineLimit(1).foregroundStyle(.secondary) }
                if !e.notes.isEmpty { Text(e.notes).lineLimit(1).font(.caption).foregroundStyle(.secondary) }
                HStack {
                    if let warning = row.warning { Text(warning).foregroundStyle(.orange) }
                    if e.uncertain || (!e.isAllDay && e.start < Date()) { Text("请核对时间").foregroundStyle(.orange) }
                    if let rule = e.recurrence { Text(["weekly":"每周","daily":"每天","monthly":"每月","yearly":"每年"][rule] ?? "重复") }
                    if let alarm = e.reminderDate { Text("提醒  " + posix.string(from: alarm)) }
                }.font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("编辑") { editing = i }.accessibilityLabel("编辑第 \(i+1) 条")
        }.padding(.horizontal,16).padding(.vertical,12)
    }
}
