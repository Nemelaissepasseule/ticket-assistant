import Foundation

/// 12306 余票查询（官方公开接口，无需登录；原生 App 无跨域限制）。
/// 借鉴开源项目 lovedaan/12306-helper 的接口探测思路（queryG 回退），
/// 仅做查询与提醒，不做自动下单。
enum TrainService {
    static func fetchTrains(from: String, to: String, date: Date, student: Bool = false) async throws -> [Train] {
        await StationStore.shared.refreshIfNeeded()
        guard let fStation = StationStore.shared.resolve(from) else {
            throw NSError(domain: "TicketAssistant", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "没找到出发站「\(from)」，检查站名或用拼音/简拼从联想里选"])
        }
        guard let tStation = StationStore.shared.resolve(to) else {
            throw NSError(domain: "TicketAssistant", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "没找到到达站「\(to)」，检查站名或用拼音/简拼从联想里选"])
        }
        let fc = fStation.code, tc = tStation.code
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let day = df.string(from: date)
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = .shared // 带 12306 登录态（用户在官方页登录后同步）
        let session = URLSession(configuration: cfg)
        // 先访问查询页拿到 Cookie，再调余票接口（与浏览器链路一致）
        var warm = URLRequest(url: URL(string: "https://kyfw.12306.cn/otn/leftTicket/init?linktypeid=dc")!)
        warm.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
                      forHTTPHeaderField: "User-Agent")
        _ = try? await session.data(for: warm)
        for endpoint in ["queryG", "queryA", "queryZ"] {
            let url = URL(string: "https://kyfw.12306.cn/otn/leftTicket/\(endpoint)"
                + "?leftTicketDTO.train_date=\(day)&leftTicketDTO.from_station=\(fc)"
                + "&leftTicketDTO.to_station=\(tc)&purpose_codes=\(student ? "0X00" : "ADULT")")!
            var req = URLRequest(url: url)
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
                         forHTTPHeaderField: "User-Agent")
            req.setValue("https://kyfw.12306.cn/otn/leftTicket/init?linktypeid=dc",
                         forHTTPHeaderField: "Referer")
            guard let (data, _) = try? await session.data(for: req),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let payload = json["data"] as? [String: Any],
                  let rows = payload["result"] as? [String] else { continue }
            let map = payload["map"] as? [String: String] ?? [:]
            return parse(rows: rows, map: map)
        }
        throw NSError(domain: "TicketAssistant", code: 2,
                      userInfo: [NSLocalizedDescriptionKey: "12306 余票接口未返回（\(fStation.name)→\(tStation.name) \(day)），可能是未到预售期或接口繁忙，稍后重试或去官方页查询"])
    }

    static func parse(rows: [String], map: [String: String]) -> [Train] {
        let seatIdx: [(String, Int)] = [("商务座", 32), ("一等座", 31), ("二等座", 30),
                                         ("软卧", 23), ("硬卧", 28), ("硬座", 29), ("无座", 26)]
        return rows.compactMap { row in
            let a = row.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard a.count > 32, !a[3].isEmpty else { return nil }
            let seats = seatIdx.compactMap { name, i -> (String, String)? in
                a[i].isEmpty ? nil : (name, a[i])
            }
            var t = Train(no: a[3], fromName: map[a[6]] ?? a[6], toName: map[a[7]] ?? a[7],
                         dep: a[8], arr: a[9], duration: a[10], seats: seats)
            t.trainNoInternal = a[2]
            if a.count > 35 { t.fromStationNo = a[16]; t.toStationNo = a[17]; t.seatTypes = a[35] }
            return t
        }
    }

    /// 票价（官方 queryTicketPrice 接口）
    static func fetchPrices(train: Train, date: Date) async -> [String: String] {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let url = URL(string: "https://kyfw.12306.cn/otn/leftTicket/queryTicketPrice"
            + "?train_no=\(train.trainNoInternal)&from_station_no=\(train.fromStationNo)"
            + "&to_station_no=\(train.toStationNo)&seat_types=\(train.seatTypes)"
            + "&train_date=\(df.string(from: date))")!
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
                     forHTTPHeaderField: "User-Agent")
        let cfg = URLSessionConfiguration.default; cfg.httpCookieStorage = .shared
        guard let (data, _) = try? await URLSession(configuration: cfg).data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = json["data"] as? [String: Any] else { return [:] }
        let keyMap = ["A9": "商务座", "M": "一等座", "O": "二等座", "A6": "软卧",
                      "A3": "硬卧", "A1": "硬座", "WZ": "无座"]
        var out: [String: String] = [:]
        for (k, name) in keyMap {
            if let v = payload[k] as? String, !v.isEmpty { out[name] = v }
        }
        return out
    }

    /// 账号乘车人（需已登录官方账号；未登录返回空）
    static func fetchPassengers() async -> [String] {
        var req = URLRequest(url: URL(string: "https://kyfw.12306.cn/otn/passengers/query")!)
        req.httpMethod = "POST"
        req.httpBody = "pageIndex=1&pageSize=30".data(using: .utf8)
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
                     forHTTPHeaderField: "User-Agent")
        let cfg = URLSessionConfiguration.default; cfg.httpCookieStorage = .shared
        guard let (data, _) = try? await URLSession(configuration: cfg).data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = json["data"] as? [String: Any],
              let list = payload["datas"] as? [[String: Any]] else { return [] }
        return list.compactMap { $0["passenger_name"] as? String }
    }

    static var ordersURL: URL {
        URL(string: "https://kyfw.12306.cn/otn/view/order.html")!
    }

    static func officialURL(from: String, to: String, date: Date) -> URL {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        var c = URLComponents(string: "https://kyfw.12306.cn/otn/leftTicket/init")!
        c.queryItems = [
            .init(name: "linktypeid", value: "dc"),
            .init(name: "fs", value: "\(StationStore.shared.resolve(from)?.name ?? from),\(Station.code(for: from) ?? "")"),
            .init(name: "ts", value: "\(StationStore.shared.resolve(to)?.name ?? to),\(Station.code(for: to) ?? "")"),
            .init(name: "date", value: df.string(from: date)),
            .init(name: "flag", value: "N,N,Y"),
        ]
        return c.url!
    }
}
