import Foundation

struct Station: Identifiable, Hashable {
    let name: String
    let code: String
    var id: String { code }
    static let common: [Station] = [
        .init(name: "北京", code: "BJP"), .init(name: "北京南", code: "VNP"),
        .init(name: "北京西", code: "BXP"), .init(name: "上海", code: "SHH"),
        .init(name: "上海虹桥", code: "AOH"), .init(name: "广州", code: "GZQ"),
        .init(name: "广州南", code: "IZQ"), .init(name: "深圳北", code: "IOQ"),
        .init(name: "杭州东", code: "HGH"), .init(name: "南京南", code: "NKH"),
        .init(name: "成都东", code: "ICW"), .init(name: "重庆北", code: "CUW"),
        .init(name: "西安北", code: "EAY"), .init(name: "武汉", code: "WHN"),
        .init(name: "长沙南", code: "CWQ"), .init(name: "郑州东", code: "ZAF"),
        .init(name: "天津", code: "TJP"), .init(name: "济南西", code: "JGK"),
        .init(name: "青岛", code: "QDK"), .init(name: "沈阳北", code: "SBT"),
        .init(name: "哈尔滨", code: "HBB"), .init(name: "合肥南", code: "ENH"),
        .init(name: "厦门北", code: "XKS"), .init(name: "昆明南", code: "KOM"),
        .init(name: "贵阳北", code: "KQW"), .init(name: "兰州西", code: "LAJ"),
        .init(name: "乌鲁木齐", code: "WMR"), .init(name: "南宁", code: "NNZ"),
        .init(name: "苏州北", code: "OHH"), .init(name: "宁波", code: "NGH"),
    ]
    static func code(for name: String) -> String? {
        common.first { $0.name == name.trimmingCharacters(in: .whitespaces) }?.code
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
