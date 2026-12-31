import Foundation

struct Station: Identifiable, Hashable {
    let name: String
    let code: String
    var pinyin: String = ""
    var abbr: String = ""
    var id: String { code }
    /// 内置兜底（全量站名运行时从 12306 station_name.js 拉取并缓存）
    static let common: [Station] = [
        .init(name: "北京", code: "BJP", pinyin: "beijing", abbr: "bj"),
        .init(name: "北京南", code: "VNP", pinyin: "beijingnan", abbr: "bjn"),
        .init(name: "北京西", code: "BXP", pinyin: "beijingxi", abbr: "bjx"),
        .init(name: "上海", code: "SHH", pinyin: "shanghai", abbr: "sh"),
        .init(name: "上海虹桥", code: "AOH", pinyin: "shanghaihongqiao", abbr: "shhq"),
        .init(name: "广州", code: "GZQ", pinyin: "guangzhou", abbr: "gz"),
        .init(name: "广州南", code: "IZQ", pinyin: "guangzhounan", abbr: "gzn"),
        .init(name: "深圳北", code: "IOQ", pinyin: "shenzhenbei", abbr: "szb"),
        .init(name: "杭州东", code: "HGH", pinyin: "hangzhoudong", abbr: "hzd"),
        .init(name: "南京南", code: "NKH", pinyin: "nanjingnan", abbr: "njn"),
        .init(name: "成都东", code: "ICW", pinyin: "chengdudong", abbr: "cdd"),
        .init(name: "重庆北", code: "CUW", pinyin: "chongqingbei", abbr: "cqb"),
        .init(name: "西安北", code: "EAY", pinyin: "xianbei", abbr: "xab"),
        .init(name: "武汉", code: "WHN", pinyin: "wuhan", abbr: "wh"),
        .init(name: "汉口", code: "HKN", pinyin: "hankou", abbr: "hk"),
        .init(name: "武昌", code: "WCN", pinyin: "wuchang", abbr: "wc"),
        .init(name: "娄底", code: "LDQ", pinyin: "loudi", abbr: "ld"),
        .init(name: "娄底南", code: "UOQ", pinyin: "loudinan", abbr: "ldn"),
        .init(name: "长沙", code: "CSQ", pinyin: "changsha", abbr: "cs"),
        .init(name: "长沙南", code: "CWQ", pinyin: "changshanan", abbr: "csn"),
        .init(name: "郑州东", code: "ZAF", pinyin: "zhengzhoudong", abbr: "zzd"),
        .init(name: "天津", code: "TJP", pinyin: "tianjin", abbr: "tj"),
        .init(name: "济南西", code: "JGK", pinyin: "jinanxi", abbr: "jnx"),
        .init(name: "青岛", code: "QDK", pinyin: "qingdao", abbr: "qd"),
        .init(name: "沈阳北", code: "SBT", pinyin: "shenyangbei", abbr: "syb"),
        .init(name: "哈尔滨", code: "HBB", pinyin: "haerbin", abbr: "heb"),
        .init(name: "合肥南", code: "ENH", pinyin: "hefeinan", abbr: "hfn"),
        .init(name: "厦门北", code: "XKS", pinyin: "xiamenbei", abbr: "xmb"),
        .init(name: "昆明南", code: "KOM", pinyin: "kunningnan", abbr: "kmn"),
        .init(name: "贵阳北", code: "KQW", pinyin: "guiyangbei", abbr: "gyb"),
        .init(name: "兰州西", code: "LAJ", pinyin: "lanzhouxi", abbr: "lzx"),
        .init(name: "乌鲁木齐", code: "WMR", pinyin: "wulumuqi", abbr: "wlmq"),
        .init(name: "南宁", code: "NNZ", pinyin: "nanning", abbr: "nn"),
        .init(name: "苏州北", code: "OHH", pinyin: "suzhoubei", abbr: "szb"),
        .init(name: "宁波", code: "NGH", pinyin: "ningbo", abbr: "nb"),
    ]
    /// 归一化：去空格、去末尾「站」（武汉站→武汉、娄底站→娄底）
    static func normalize(_ raw: String) -> String {
        var n = raw.trimmingCharacters(in: .whitespaces)
        if n.count > 2, n.hasSuffix("站") { n = String(n.dropLast()) }
        return n
    }
    static func code(for name: String) -> String? {
        StationStore.shared.resolve(name)?.code
    }
}

/// 全量站名：运行时拉取 12306 station_name.js（3440 站），本地缓存 7 天；
/// 拉取失败用缓存，再失败用内置兜底。支持站名/拼音/简拼联想。
final class StationStore: ObservableObject {
    static let shared = StationStore()
    @Published private(set) var all: [Station] = Station.common
    private let cacheKey = "station-names-v1"
    private let cacheDateKey = "station-names-date"
    private var loading = false

    init() {
        if let cached = UserDefaults.standard.string(forKey: cacheKey) {
            let parsed = Self.parse(cached)
            if parsed.count > 1000 { all = parsed }
        }
        Task { await refreshIfNeeded() }
    }

    func refreshIfNeeded() async {
        let last = UserDefaults.standard.double(forKey: cacheDateKey)
        guard !loading, Date().timeIntervalSince1970 - last > 7 * 86400 || all.count <= 1000 else { return }
        loading = true; defer { loading = false }
        let url = URL(string: "https://kyfw.12306.cn/otn/resources/js/framework/station_name.js")!
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
                     forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8) else { return }
        let parsed = Self.parse(text)
        guard parsed.count > 1000 else { return }
        await MainActor.run { self.all = parsed }
        UserDefaults.standard.set(text, forKey: cacheKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: cacheDateKey)
    }

    static func parse(_ js: String) -> [Station] {
        guard let a = js.firstIndex(of: "'"), let b = js.lastIndex(of: "'"), a < b else { return [] }
        return js[js.index(after: a)..<b].split(separator: "@").compactMap { part in
            let f = part.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 5, !f[1].isEmpty, !f[2].isEmpty else { return nil }
            return Station(name: f[1], code: f[2], pinyin: f[3], abbr: f[4])
        }
    }

    func resolve(_ raw: String) -> Station? {
        let n = Station.normalize(raw)
        if let s = all.first(where: { $0.name == n }) { return s }
        let low = n.lowercased()
        if let s = all.first(where: { $0.pinyin == low || $0.abbr == low || $0.code.lowercased() == low }) { return s }
        return all.first { $0.name.hasPrefix(n) }
    }

    func suggestions(for raw: String, limit: Int = 8) -> [Station] {
        let n = Station.normalize(raw)
        guard !n.isEmpty else { return [] }
        let low = n.lowercased()
        var scored: [(Int, Station)] = []
        for s in all {
            var score: Int? = nil
            if s.name == n { score = 0 }
            else if s.name.hasPrefix(n) { score = 1 }
            else if s.name.contains(n) { score = 2 }
            else if s.pinyin.hasPrefix(low) || s.abbr.hasPrefix(low) { score = 3 }
            else if s.pinyin.contains(low) { score = 4 }
            if let score { scored.append((score, s)) }
        }
        return scored.sorted { $0.0 < $1.0 }.prefix(limit).map(\.1)
    }
}

struct Train: Identifiable {
    let no: String
    let fromName: String
    let toName: String
    let dep: String
    let arr: String
    let duration: String
    let seats: [(name: String, value: String)]
    var trainNoInternal: String = ""
    var fromStationNo: String = ""
    var toStationNo: String = ""
    var seatTypes: String = ""
    var prices: [String: String] = [:]
    var id: String { no + dep }
}

struct GrabTask: Identifiable, Codable {
    var id = UUID()
    var from: String
    var to: String
    var date: Date
    var trainNo: String
    var saleTime: Date
    var seats: [String]
    var ticketTypes: [String]
    var passengers: [String]
    var created = Date()
    var alerted = false
}

@MainActor
final class TaskStore: ObservableObject {
    @Published var tasks: [GrabTask] = [] { didSet { save() } }
    @Published var passengers: [String] = ["本人"] { didSet { save() } }
    private let key = "ticket-assistant-v1"
    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([GrabTask].self, from: data) {
            tasks = decoded
        }
        if let p = UserDefaults.standard.stringArray(forKey: key + "-passengers") {
            passengers = p
        }
    }
    private func save() {
        if let data = try? JSONEncoder().encode(tasks) {
            UserDefaults.standard.set(data, forKey: key)
        }
        UserDefaults.standard.set(passengers, forKey: key + "-passengers")
    }
}
