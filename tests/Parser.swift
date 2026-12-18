import Foundation

func checkParser() throws {
    let a = try LocalParser.parse("明天下午3点在3楼会议室开会，提前30分钟提醒")
    precondition(a.title == "开会" && a.location == "3楼会议室" && a.reminderMinutes == 30)
    precondition(Calendar.current.isDateInTomorrow(a.start) && a.end.timeIntervalSince(a.start) == 3600)
    let b = try LocalParser.parse("下周一下午两点半到4:30开会")
    precondition(b.title == "开会" && b.end.timeIntervalSince(b.start) == 7200)
    let cal = Calendar.current
    let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: b.start)).day!
    precondition((1...7).contains(days) && cal.component(.weekday, from: b.start) == 2)
    let c = try LocalParser.parse("每天07:30跑步")
    precondition(c.recurrence == "daily" && c.title == "跑步" && cal.component(.hour, from: c.start) == 7)
    for bad in ["今天25:90开会","2026-02-30开会","无日期"] {
        precondition((try? LocalParser.parse(bad)) == nil)
    }
    var sample = a
    sample.applyDefaultReminder(15)
    precondition(sample.reminderMinutes == 30)
    sample.reminderMinutes = nil
    sample.applyDefaultReminder(-1)
    precondition(sample.reminderMinutes == nil)
    sample.applyDefaultReminder(0)
    precondition(sample.reminderMinutes == 0)
    sample.reminderMinutes = nil
    sample.applyDefaultReminder(15)
    precondition(sample.reminderMinutes == 15)
    sample.suppressReminder = true
    sample.applyDefaultReminder(10)
    precondition(sample.reminderMinutes == nil)
    let fixed = posix.date(from:"2026-12-17 10:00")!
    let original = try LocalParser.parse("明天（2026年12月20日）全天休假")
    precondition(original.isAllDay && original.title == "休假")
    precondition(posix.string(from:original.start) == "2026-12-20 00:00")
    precondition(posix.string(from:original.end) == "2026-12-21 00:00")
    var conflicting = a
    conflicting.start = posix.date(from:"2026-12-18 23:30")!
    conflicting.end = posix.date(from:"2026-12-19 00:30")!
    for date in ["12月20日","12月20号","2026-12-20","12/20","2026.12.20"] {
        let corrected = try LLMParser.reconcile([conflicting],source:"明天（"+date+"）23:30 开会",now:fixed)[0]
        precondition(posix.string(from:corrected.start) == "2026-12-20 23:30")
        precondition(posix.string(from:corrected.end) == "2026-12-21 00:30")
        precondition(ConfirmationMode.quick.reason(for:corrected,source:"明天 "+date,now:fixed) == nil)
    }
    let rows = try LocalParser.parseEvents("明天，2026年12月20日全天休假；后天下午三点开会")
    precondition(rows.count == 2 && rows[0].isAllDay && !rows[1].isAllDay)
    let invalid = try? LocalParser.parse("明天（2026年2月30日）全天开会")
    precondition(invalid == nil)
    var full = try LLMParser.decodeEvents(#"{"events":[{"title":"跨年","start":"2026-12-31 00:00","end":"2027-01-01 00:00","all_day":true}]}"#)[0]
    full.applyDefaultReminder(15)
    precondition(full.reminderMinutes == nil && full.dayLabel == "2026-12-31 · 全天")
    full.reschedule(to:fixed)
    precondition(full.isAllDay && posix.string(from:full.end) == "2026-12-18 00:00")
    full.setAllDay(false)
    precondition(posix.string(from:full.start) == "2026-12-17 09:00")
    var preview = a
    let fire = preview.reminderDate
    preview.switchPreviewDay(true, prior: a)
    precondition(preview.isAllDay && preview.reminderDate == fire && preview.reminderMinutes == -870)
    preview.switchPreviewDay(false, prior: a)
    precondition(preview.start == a.start && preview.end == a.end && preview.reminderMinutes == 30)
    var multi = a
    multi.end = cal.date(byAdding:.day,value:2,to:cal.startOfDay(for:a.start))!
    preview = multi
    preview.switchPreviewDay(true, prior: multi)
    preview.switchPreviewDay(false, prior: multi)
    precondition(preview.end == multi.end)
    preview.suppressReminder = true
    preview.switchPreviewDay(true, prior: multi)
    precondition(preview.reminderDate == nil)
    precondition(ReminderOptions.minutes == [0,5,10,15,30,60,120,1440])
    precondition(ReminderOptions.label(120) == "提前 2 小时")
    precondition(ReminderOptions.label(1440) == "提前 1 天")
    print("All-day and explicit dates PASS")
    print("Parser and reminder tests PASS")
}

func checkProviders() throws {
    precondition(Set(Provider.catalog.map(\.id)).count == Provider.catalog.count)
    for item in Provider.catalog where item.id != "custom" {
        let req = try Provider.request(item.base,"chat/completions","sample")
        precondition(req.url?.absoluteString == item.base + "/chat/completions")
        precondition(req.value(forHTTPHeaderField:"Authorization") == "Bearer sample")
        let anonymous = try? Provider.request(item.base,"models","")
        precondition((anonymous != nil) == Provider.local(item.base))
    }
    precondition((try? Provider.request("http://example.org","models","sample")) == nil)
    let ds = Provider.find("deepseek")
    for id in ["deepseek-v4-flash","deepseek-chat","ds-flash"] {
        precondition(ds.configuredModel(id,endpoint:ds.base) == "deepseek-flash")
    }
    precondition(ds.configuredModel("deepseek-v4-pro",endpoint:ds.base) == "deepseek-v4-pro")
    precondition(ds.configuredModel("ds-flash",endpoint:"https://example.org") == "ds-flash")
    let cleaned = try Provider.request(ds.base,"models","\u{200B}  Bearer sample  \n")
    precondition(cleaned.value(forHTTPHeaderField:"Authorization") == "Bearer sample")
    precondition((try? Provider.request(ds.base,"models","one two")) == nil)
    precondition(Provider.chatModels([["id":"deepseek-v4-flash"],["id":"deepseek-flash"]]) == ["deepseek-flash"])
    print("Provider routes PASS", Provider.catalog.count - 1)
}

func checkCatalog() {
    let sample: [[String:Any]] = [
        ["id":"gpt-6.3-astra"],["id":"gpt-6.2-astra"],["id":"gpt-6.2-sol"],["id":"gpt-6-luna"],
        ["id":"gpt-6.3-astra-healthcare"],["id":"gpt-6-live"],["id":"gpt-4o-mini"],
        ["id":"gpt-6-luna"],["id":"gpt-6.3-astra-2026-12-01"],["id":"gpt-6-test","deprecated":true],
        ["id":"embedding-1"],["id":"retired-model"],["id":"test","status":"offline"]
    ]
    precondition(Set(Provider.chatModels(sample,openAI:true)) == ["gpt-6.3-astra","gpt-6.2-sol","gpt-6-luna"])
    let data = Data(#"{"error":{"code":"credit_balance_exhausted","type":"insufficient_quota"}}"#.utf8)
    precondition(LLMParser.failure(429,data:data).contains("余额"))
    precondition(LLMParser.failure(429,data:Data()).contains("频繁"))
    print("Model filters and quota errors PASS")
}

func checkConfirmation() throws {
    precondition(SourceEditor.cleaned("  \n\t ").isEmpty)
    precondition(SourceEditor.cleaned("  明天开会\n地点改到三楼  ") == "明天开会\n地点改到三楼")
    let explicit = "明天下午三点开会"
    var e = try LocalParser.parse(explicit)
    precondition(ConfirmationMode.smart.reason(for:e, source:explicit) == nil)
    precondition(LLMParser.validProbe([e],now:Date()))
    precondition(!LLMParser.validProbe([e,e],now:Date()))
    var wrong = e
    wrong.reschedule(to: e.start.addingTimeInterval(86400))
    precondition(!LLMParser.validProbe([wrong],now:Date()))
    for mode in ConfirmationMode.allCases {
        precondition(mode.reason(for:wrong,source:explicit) != nil)
    }
    precondition(ConfirmationMode.always.reason(for:e, source:explicit) != nil)
    precondition(ConfirmationMode.quick.reason(for:e, source:"明天开会") == nil)
    for text in ["明天开会","明天三点开会","暂定明天下午三点开会","下午三点开会","昨天15:00开会","每天07:30跑步"] {
        let draft = try LocalParser.parse(text)
        precondition(ConfirmationMode.smart.reason(for:draft,source:text) != nil,text)
    }
    precondition(ConfirmationMode.quick.reason(for:e, source:"下午3点开会") != nil)
    e.uncertain = true
    precondition(ConfirmationMode.smart.reason(for:e, source:explicit) != nil)
    let originalEnd = e.end
    e.reschedule(to:e.start.addingTimeInterval(1800))
    precondition(e.end == originalEnd.addingTimeInterval(1800))
    precondition(e.validationMessage == nil)
    e.end = e.start
    precondition(e.validationMessage != nil)
    e.end = originalEnd
    e.title = " "
    precondition(e.validationMessage != nil)
    print("Confirmation PASS")
}

func checkEventIdentity() {
    let start = Date(timeIntervalSince1970: 1800000000)
    let end = start.addingTimeInterval(3600)
    let id = EventIdentity("Tocal  评审会", start, end)
    precondition(id == EventIdentity("  ＴＯＣＡＬ\n评审会 ", start.addingTimeInterval(1), end))
    precondition(id != EventIdentity("Tocal 例会", start, end))
    precondition(id != EventIdentity("Tocal 评审会", start.addingTimeInterval(60), end))
    precondition(id != EventIdentity("Tocal 评审会", start, end.addingTimeInterval(60)))
    print("Duplicate matching PASS")
}

func checkBatch() throws {
    let a = try LocalParser.parseEvents("周一上午十点组会，周三下午两点半见导师，周五晚上七点聚餐")
    precondition(a.map(\.title) == ["组会","见导师","聚餐"])
    let b = try LocalParser.parseEvents("明天上午9点到10点开会，提前15分钟提醒；下午三点复查\n后天10:00上课")
    precondition(b.count == 3 && b[0].reminderMinutes == 15 && b[1].reminderMinutes == nil)
    precondition(Calendar.current.isDateInTomorrow(b[1].start) && !Calendar.current.isDateInTomorrow(b[2].start))
    let row = #"{"title":"组会","start":"2027-03-04 10:00","end":"2027-03-04 11:00"}"#
    let legacy = try LLMParser.decodeEvents(row)
    let batch = try LLMParser.decodeEvents("{\"events\":[\(row),\(row)]}")
    precondition(legacy.count == 1 && batch.count == 2)
    precondition((try? LLMParser.decodeEvents("{\"events\":[\(row),{}]}")) == nil)
    precondition((try? LLMParser.decodeEvents("{\"events\":[]}")) == nil)
    let screenshot = try LocalParser.parseEvents("会议安排\n明天下午3点在三楼会议室开会，提前15分钟提醒\n后天上午10点在图书馆见导师，请带论文初稿")
    precondition(screenshot.count == 2 && screenshot[0].title == "开会" && screenshot[0].reminderMinutes == 15)
    print("Batch parsing PASS")
}
