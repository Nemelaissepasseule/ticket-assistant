import Foundation

/// 12306 余票查询（官方公开接口，无需登录；原生 App 无跨域限制）。
/// 借鉴开源项目 lovedaan/12306-helper 的接口探测思路（queryG 回退），
/// 仅做查询与提醒，不做自动下单。
enum TrainService {
    static func fetchTrains(from: String, to: String, date: Date) async throws -> [Train] {
        guard let fc = Station.code(for: from), let tc = Station.code(for: to) else {
            throw NSError(domain: "TicketAssistant", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "站名不在常用列表，请在 12306 官方查询"])
        }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let day = df.string(from: date)
        let session = URLSession(configuration: .default)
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
                      userInfo: [NSLocalizedDescriptionKey: "12306 接口未返回，请稍后重试或去官方页查询"])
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
            .init(name: "fs", value: "\(from),\(Station.code(for: from) ?? "")"),
            .init(name: "ts", value: "\(to),\(Station.code(for: to) ?? "")"),
            .init(name: "date", value: df.string(from: date)),
            .init(name: "flag", value: "N,N,Y"),
        ]
        return c.url!
    }
}
