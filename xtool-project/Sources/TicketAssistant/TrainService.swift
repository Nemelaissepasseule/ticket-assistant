import Foundation

/// 12306 余票查询（官方公开接口，无需登录；原生 App 无跨域限制）。
/// 借鉴开源项目 lovedaan/12306-helper 的接口探测思路（queryG 回退），
/// 仅做查询与提醒，不做自动下单。
enum TrainService {
    static func fetchTrains(from: String, to: String, date: Date) async throws -> [Train] {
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
                + "&leftTicketDTO.to_station=\(tc)&purpose_codes=ADULT")!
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
            return Train(no: a[3], fromName: map[a[6]] ?? a[6], toName: map[a[7]] ?? a[7],
                         dep: a[8], arr: a[9], duration: a[10], seats: seats)
        }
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
