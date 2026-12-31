import SwiftUI
import UserNotifications

struct ContentView: View {
    var body: some View {
        TabView {
            SearchView()
                .tabItem { Label("查票", systemImage: "magnifyingglass") }
            TaskListView()
                .tabItem { Label("抢票", systemImage: "timer") }
            WatchView()
                .tabItem { Label("监控", systemImage: "bell") }
            MeView()
                .tabItem { Label("我的", systemImage: "person.crop.circle") }
        }
    }
}


// MARK: - 车站选择（点开搜索列表：全量站名，中文/拼音/简拼，热门+历史）
struct StationField: View {
    let label: String
    @Binding var text: String
    @State private var showPicker = false
    var body: some View {
        Button { showPicker = true } label: {
            HStack {
                Text(label).foregroundStyle(.primary)
                Spacer()
                Text(text.isEmpty ? "选择车站" : text)
                    .foregroundStyle(text.isEmpty ? .secondary : .primary)
                Image(systemName: "chevron.right")
                    .font(.footnote).foregroundStyle(.tertiary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showPicker) {
            StationPickerView(title: label) { picked in text = picked }
        }
    }
}

struct StationPickerView: View {
    let title: String
    let onPick: (String) -> Void
    @Environment(\.dismiss) var dismiss
    @ObservedObject private var stations = StationStore.shared
    @State private var query = ""
    @AppStorage("station-history") private var historyRaw = ""

    private var history: [String] {
        historyRaw.split(separator: ",").map(String.init).filter { !$0.isEmpty }
    }
    private var results: [Station] {
        query.trimmingCharacters(in: .whitespaces).isEmpty
            ? [] : stations.suggestions(for: query, limit: 50)
    }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    if !history.isEmpty {
                        Section("历史记录") {
                            ForEach(history, id: \.self) { name in
                                stationRow(name: name, sub: stations.resolve(name)?.pinyin ?? "")
                            }
                        }
                    }
                    Section("热门车站") {
                        ForEach(Station.common) { st in
                            stationRow(name: st.name, sub: st.pinyin)
                        }
                    }
                } else if results.isEmpty {
                    ContentUnavailableView("没找到「\(query)」",
                        systemImage: "magnifyingglass",
                        description: Text("换个站名、拼音或简拼试试，如 loudi / ld。"))
                } else {
                    ForEach(results) { st in
                        stationRow(name: st.name, sub: "\(st.pinyin) · \(st.abbr)")
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "站名 / 拼音 / 简拼")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .task { await stations.refreshIfNeeded() }
        }
    }

    private func stationRow(name: String, sub: String) -> some View {
        Button {
            var h = history.filter { $0 != name }
            h.insert(name, at: 0)
            historyRaw = h.prefix(10).joined(separator: ",")
            onPick(name)
            dismiss()
        } label: {
            HStack {
                Text(name).foregroundStyle(.primary)
                Spacer()
                Text(sub).font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 查票
struct SearchView: View {
    @EnvironmentObject var store: TaskStore
    @State private var mode = 0 // 0 火车 1 机票
    @State private var from = "北京"
    @State private var to = "上海"
    @State private var date = Calendar.current.date(byAdding: .day, value: 7, to: Date())!
    @State private var trains: [Train] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var sheetTask: GrabTask?
    @State private var student = false
    @State private var onlyGD = false
    @State private var onlyAvailable = false

    var body: some View {
        NavigationStack {
            List {
                Picker("类型", selection: $mode) {
                    Text("火车").tag(0)
                    Text("机票").tag(1)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                Section {
                    if mode == 0 {
                        StationField(label: "出发站", text: $from)
                        StationField(label: "到达站", text: $to)
                    } else {
                        HStack {
                            Text("出发城市"); Spacer()
                            TextField("北京", text: $from).multilineTextAlignment(.trailing)
                        }
                        HStack {
                            Text("到达城市"); Spacer()
                            TextField("上海", text: $to).multilineTextAlignment(.trailing)
                        }
                    }
                    DatePicker("日期", selection: $date, in: Date()..., displayedComponents: .date)
                    Button {
                        swap(&from, &to)
                    } label: {
                        Label("交换出发与到达", systemImage: "arrow.up.arrow.down")
                    }
                }

                if mode == 0 {
                    Section {
                        Toggle("学生票", isOn: $student)
                        Toggle("只看高铁/动车 (G/D)", isOn: $onlyGD)
                        Toggle("只看有票", isOn: $onlyAvailable)
                    }
                }

                Section {
                    Button {
                        Task { await search() }
                    } label: {
                        if loading { ProgressView() } else { Text("查询").fontWeight(.semibold) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(loading)
                }

                if mode == 1 {
                    Section("机票搜索") {
                        flightLink("携程机票", "https://flights.ctrip.com/online/list/oneway")
                        flightLink("飞猪机票", "https://www.fliggy.com/")
                        flightLink("去哪儿机票", "https://flight.qunar.com/")
                    }
                    Section {
                        Text("平台不开放免登录机票接口，价格与余票以跳转后的实时结果为准。选好航班后可把放票时间设为抢票任务。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }

                if let errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                }

                ForEach(filteredTrains) { train in
                    TrainRow(train: train) {
                        sheetTask = GrabTask(from: from, to: to, date: date, trainNo: train.no,
                                             saleTime: defaultSale(), seats: ["二等座"],
                                             ticketTypes: ["成人票"],
                                             passengers: Array(store.passengers.prefix(1)))
                    } buy: {
                        open(TrainService.officialURL(from: from, to: to, date: date))
                    }
                }

                if mode == 0 {
                    Section {
                        Button("在 12306 官方查真实余票") {
                            open(TrainService.officialURL(from: from, to: to, date: date))
                        }
                    }
                }
            }
            .navigationTitle("查票")
            .sheet(item: $sheetTask) { task in
                TaskEditView(task: task)
            }
        }
    }

    private var filteredTrains: [Train] {
        trains.filter { t in
            (!onlyGD || t.no.hasPrefix("G") || t.no.hasPrefix("D"))
            && (!onlyAvailable || t.seats.contains { $0.value == "有" || Int($0.value) != nil })
        }
    }

    private func flightLink(_ name: String, _ url: String) -> some View {
        Button {
            open(URL(string: url)!)
        } label: {
            HStack { Text(name).foregroundStyle(.primary); Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary) }
                .frame(minHeight: 44)
        }
    }

    private func search() async {
        guard mode == 0 else { return }
        loading = true; errorText = nil
        do {
            trains = try await TrainService.fetchTrains(from: from, to: to, date: date, student: student)
            for i in trains.indices.prefix(20) {
                trains[i].prices = await TrainService.fetchPrices(train: trains[i], date: date)
            }
            if trains.isEmpty { errorText = "没有查到车次，换个日期或去官方页确认。" }
        } catch {
            trains = []
            errorText = error.localizedDescription
        }
        loading = false
    }

    private func defaultSale() -> Date {
        var c = Calendar.current.dateComponents([.year, .month, .day],
            from: Calendar.current.date(byAdding: .day, value: 1, to: Date())!)
        c.hour = 10; c.minute = 0
        return Calendar.current.date(from: c)!
    }

    private func open(_ url: URL) { UIApplication.shared.open(url) }
}

struct TrainRow: View {
    let train: Train
    let makeTask: () -> Void
    let buy: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(train.no).font(.title3.bold())
                Text(train.no.hasPrefix("G") ? "高速动车组" : train.no.hasPrefix("D") ? "动车组" : "快速列车")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                VStack(alignment: .leading) {
                    Text(train.dep).font(.title2.weight(.semibold)).monospacedDigit()
                    Text(train.fromName).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(spacing: 4) {
                    Text(train.duration.replacingOccurrences(of: ":", with: "小时") + "分")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    Rectangle().fill(Color.secondary.opacity(0.3)).frame(height: 1)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text(train.arr).font(.title2.weight(.semibold)).monospacedDigit()
                    Text(train.toName).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            FlowChips(items: train.seats.map { "\($0.name) \(seatText($0.value))" + (train.prices[$0.name].map { " ¥\($0)" } ?? "") },
                      colors: train.seats.map { seatColor($0.value) })
            HStack(spacing: 10) {
                Button("设为抢票任务", action: makeTask)
                    .buttonStyle(.bordered).frame(maxWidth: .infinity, minHeight: 44)
                Button("去 12306 购票", action: buy)
                    .buttonStyle(.borderedProminent).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(.vertical, 6)
    }
    private func seatText(_ v: String) -> String {
        v == "有" ? "有票" : v == "无" ? "无票" : v == "候补" ? "候补" : "剩 \(v) 张"
    }
    private func seatColor(_ v: String) -> Color {
        if v == "有" || (Int(v) ?? 0) > 10 { return .green }
        if Int(v) != nil { return .orange }
        if v == "候补" { return .accentColor }
        return .secondary
    }
}

struct FlowChips: View {
    let items: [String]
    let colors: [Color]
    var body: some View {
        // 简化版横向滚动 chips，避免引入额外布局代码
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, text in
                    Text(text).font(.caption.weight(.medium))
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(colors[i].opacity(0.12), in: Capsule())
                        .foregroundStyle(colors[i])
                }
            }
        }
    }
}

// MARK: - 抢票任务
struct TaskListView: View {
    @EnvironmentObject var store: TaskStore
    @State private var editing: GrabTask?
    @State private var now = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            List {
                if store.tasks.isEmpty {
                    ContentUnavailableView("还没有抢票任务",
                        systemImage: "timer",
                        description: Text("在查票页选好车次，或点右上角新建。开售前把一切备好，到点只剩确认。"))
                }
                ForEach(store.tasks) { task in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(task.from) → \(task.to)\(task.trainNo.isEmpty ? "" : " · \(task.trainNo)")")
                            .font(.headline)
                        Text("乘车 \(task.date.formatted(date: .abbreviated, time: .omitted)) · \(task.seats.joined(separator: " / ")) · \(task.ticketTypes.joined(separator: "、"))")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text(countText(task.saleTime.timeIntervalSince(now)))
                            .font(.system(size: 40, weight: .bold)).monospacedDigit()
                            .foregroundStyle(task.saleTime <= now ? .red : .primary)
                        ProgressView(value: progress(task))
                        HStack(spacing: 10) {
                            Button("直达 12306 购票") {
                                UIApplication.shared.open(
                                    TrainService.officialURL(from: task.from, to: task.to, date: task.date))
                            }
                            .buttonStyle(.borderedProminent).frame(maxWidth: .infinity, minHeight: 44)
                            Button("删除", role: .destructive) {
                                store.tasks.removeAll { $0.id == task.id }
                            }
                            .buttonStyle(.bordered).frame(minHeight: 44)
                        }
                    }
                    .padding(.vertical, 6)
                }
                Section {
                    Text("任务保存在本机。开售到点自动查询余票、有票强提醒、自动打开 12306 官方购票页（已带出发/到达/日期）。提交订单由你在官方页面确认，本工具不绕过验证码、不自动提交订单。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("抢票任务")
            .toolbar {
                Button {
                    editing = GrabTask(from: "北京", to: "上海",
                        date: Calendar.current.date(byAdding: .day, value: 7, to: Date())!,
                        trainNo: "",
                        saleTime: Calendar.current.date(byAdding: .day, value: 1, to: Date())!,
                        seats: ["二等座"], ticketTypes: ["成人票"],
                        passengers: Array(store.passengers.prefix(1)))
                } label: { Image(systemName: "plus") }
            }
            .sheet(item: $editing) { task in TaskEditView(task: task) }
            .onReceive(timer) { t in
                now = t
                for i in store.tasks.indices
                where !store.tasks[i].alerted && store.tasks[i].saleTime <= t {
                    store.tasks[i].alerted = true
                    let task = store.tasks[i]
                    Notifier.fire(task: task)
                    Task {
                        // 开售自动查询：有票强提醒，并自动打开官方购票页（带出发/到达/日期预选）
                        if let trains = try? await TrainService.fetchTrains(
                            from: task.from, to: task.to, date: task.date),
                           let hit = task.trainNo.isEmpty ? trains.first
                               : trains.first(where: { $0.no == task.trainNo }),
                           hit.seats.contains(where: { task.seats.contains($0.name)
                               && ($0.value == "有" || Int($0.value) != nil) }) {
                            Notifier.notify(title: "有票了",
                                body: "\(task.from)→\(task.to) \(hit.no) 有票，正在打开 12306 官方购票页，确认提交即可")
                        }
                        await MainActor.run {
                            UIApplication.shared.open(
                                TrainService.officialURL(from: task.from, to: task.to, date: task.date))
                        }
                    }
                }
            }
        }
    }

    private func progress(_ task: GrabTask) -> Double {
        let total = max(task.saleTime.timeIntervalSince(task.created), 1)
        return min(1, max(0, now.timeIntervalSince(task.created) / total))
    }
    private func countText(_ ms: TimeInterval) -> String {
        if ms <= 0 { return "已开售" }
        let s = Int(ms), d = s / 86400, h = s % 86400 / 3600, m = s % 3600 / 60, ss = s % 60
        return (d > 0 ? "\(d)天 " : "") + String(format: "%02d:%02d:%02d", h, m, ss)
    }
}

struct TaskEditView: View {
    @EnvironmentObject var store: TaskStore
    @Environment(\.dismiss) var dismiss
    @State var task: GrabTask
    private let seatOptions = ["二等座", "一等座", "商务座", "硬卧", "软卧", "硬座", "无座"]
    private let typeOptions = ["成人票", "学生票", "儿童票"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    StationField(label: "出发站", text: $task.from)
                    StationField(label: "到达站", text: $task.to)
                    DatePicker("乘车日期", selection: $task.date, displayedComponents: .date)
                    TextField("意向车次，如 G1，可留空", text: $task.trainNo)
                    DatePicker("开售时间", selection: $task.saleTime)
                }
                Section("席别（可多选）") {
                    ForEach(seatOptions, id: \.self) { seat in
                        Toggle(seat, isOn: binding($task.seats, seat))
                    }
                }
                Section("购票类型") {
                    ForEach(typeOptions, id: \.self) { type in
                        Toggle(type, isOn: binding($task.ticketTypes, type))
                    }
                }
                Section("乘车人") {
                    ForEach(store.passengers, id: \.self) { name in
                        Toggle(name, isOn: binding($task.passengers, name))
                    }
                }
            }
            .navigationTitle("抢票任务")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        task.trainNo = task.trainNo.uppercased()
                        if let i = store.tasks.firstIndex(where: { $0.id == task.id }) {
                            store.tasks[i] = task
                        } else {
                            store.tasks.insert(task, at: 0)
                        }
                        Notifier.schedule(task: task)
                        dismiss()
                    }
                    .disabled(task.from.isEmpty || task.to.isEmpty || task.seats.isEmpty)
                }
            }
        }
        .presentationDetents([.large])
    }

    private func binding(_ array: Binding<[String]>, _ value: String) -> Binding<Bool> {
        Binding(get: { array.wrappedValue.contains(value) },
                set: { on in
                    if on { array.wrappedValue.append(value) }
                    else { array.wrappedValue.removeAll { $0 == value } }
                })
    }
}

// MARK: - 监控
struct WatchView: View {
    @EnvironmentObject var store: TaskStore
    @AppStorage("watchOn") private var watchOn = false
    @AppStorage("watchEvery") private var watchEvery = 60
    @State private var log: [String] = []
    @State private var lastSummary: [UUID: String] = [:]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("开启余票监控", isOn: $watchOn)
                    Picker("刷新间隔", selection: $watchEvery) {
                        Text("30 秒").tag(30)
                        Text("1 分钟").tag(60)
                        Text("3 分钟").tag(180)
                        Text("5 分钟").tag(300)
                    }
                } footer: {
                    Text("对已保存任务定时刷新真实余票，有变化立刻通知。App 在前台时最可靠；开售提醒走系统通知，锁屏也能收到。")
                }
                Section {
                    Button("开启系统通知") { Notifier.requestPermission() }
                }
                if !log.isEmpty {
                    Section("监控记录") {
                        ForEach(Array(log.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.subheadline)
                        }
                    }
                }
            }
            .navigationTitle("余票监控")
            .task(id: watchOn) {
                guard watchOn else { return }
                while !Task.isCancelled {
                    await refreshAll()
                    try? await Task.sleep(for: .seconds(watchEvery))
                }
            }
        }
    }

    private func refreshAll() async {
        for task in store.tasks {
            guard let trains = try? await TrainService.fetchTrains(
                from: task.from, to: task.to, date: task.date) else { continue }
            let hit = task.trainNo.isEmpty ? trains.first
                : trains.first { $0.no == task.trainNo }
            let summary = hit.map { train in
                task.seats.map { seat in
                    "\(seat) \(train.seats.first { $0.name == seat }?.value ?? "无此席别")"
                }.joined(separator: " · ")
            } ?? "未找到意向车次"
            let line = "\(Date().formatted(date: .omitted, time: .standard)) \(task.from)→\(task.to) \(summary)"
            if lastSummary[task.id] != summary {
                if lastSummary[task.id] != nil {
                    Notifier.notify(title: "余票变化", body: "\(task.from)→\(task.to) \(summary)")
                }
                lastSummary[task.id] = summary
                log.insert(line, at: 0)
            }
        }
    }
}

// MARK: - 我的
struct MeView: View {
    @EnvironmentObject var store: TaskStore
    @ObservedObject private var login = Login12306.shared
    @State private var newName = ""
    @State private var showLogin = false
    var body: some View {
        NavigationStack {
            List {
                Section("12306 账号") {
                    LabeledContent("登录状态",
                        value: login.checking ? "检测中…" : login.loggedIn ? "已登录" : "未登录")
                    if login.loggedIn {
                        Button("退出登录", role: .destructive) {
                            Task { await login.logout() }
                        }
                    } else {
                        Button("登录 12306 账号") { showLogin = true }
                    }
                    Text("打开 12306 官方登录页，你自己输入账号密码或扫码，凭据不经过本 App、不存储密码。登录后查询自动带登录态。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("订单") {
                    Button("我的订单（12306 官方）") {
                        UIApplication.shared.open(TrainService.ordersURL)
                    }
                    Text("订单查询、退改签在 12306 官方页完成，登录后自动带账号。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("常用乘车人") {
                    Button("同步 12306 账号乘车人") {
                        Task {
                            let names = await TrainService.fetchPassengers()
                            if !names.isEmpty { store.passengers = names }
                        }
                    }
                    ForEach(store.passengers, id: \.self) { name in Text(name) }
                        .onDelete { store.passengers.remove(atOffsets: $0) }
                    HStack {
                        TextField("姓名（仅存本机）", text: $newName)
                        Button("添加") {
                            let n = newName.trimmingCharacters(in: .whitespaces)
                            if !n.isEmpty { store.passengers.append(n); newName = "" }
                        }
                    }
                }
                Section("数据") {
                    LabeledContent("火车余票", value: "12306 官方接口直连")
                    LabeledContent("机票", value: "跳转平台搜索")
                    LabeledContent("任务存储", value: "仅本机")
                }
                Section {
                    Text("界面按 Apple HIG 设计，并经 unslop / Impeccable / UI UX Pro Max / taste-skill 联合审计。开源借鉴 lovedaan/12306-helper 的查询思路，未复制自动下单代码。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("我的")
            .sheet(isPresented: $showLogin, onDismiss: {
                Task { await login.refreshStatus() }
            }) { Login12306Sheet() }
            .task { await login.refreshStatus() }
        }
    }
}

// MARK: - 通知
enum Notifier {
    static func requestPermission() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }
    static func schedule(task: GrabTask) {
        requestPermission()
        let content = UNMutableNotificationContent()
        content.title = "抢票开售"
        content.body = "\(task.from) → \(task.to)\(task.trainNo.isEmpty ? "" : " \(task.trainNo)") 已到开售时间，打开抢票助手直达 12306 购票"
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second], from: task.saleTime),
            repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: task.id.uuidString, content: content, trigger: trigger))
    }
    static func fire(task: GrabTask) {
        notify(title: "抢票开售",
               body: "\(task.from) → \(task.to) 已到开售时间，立即直达 12306 购票")
    }
    static func notify(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body; content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}
