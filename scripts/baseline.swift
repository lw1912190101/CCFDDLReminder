// 用同一份真实 RSS 生成双端可共用的离线会议目录，保留来源和快照时间。
import Foundation

@main
struct CatalogSnapshot {
    static func main() throws {
        guard CommandLine.arguments.count == 3 else {
            print("usage: baseline feed.xml baseline.json")
            exit(2)
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let items = try CCFDDLParser.parseRSS(data)
        let catalog = CCFDDLParser.buildCatalog(from: items)
        guard catalog.count >= 200, items.contains(where: { $0.ccf.core == "A*" }) else {
            throw CCFDDLParser.ParserError.emptyFeed
        }
        let snapshot = DataRoot(fetched_at: ISO8601DateFormatter().string(from: Date()),
                                source: CCFDDLParser.rssURL.absoluteString,
                                count: 0, items: [], catalog: catalog)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(snapshot).write(to: URL(fileURLWithPath: CommandLine.arguments[2]), options: .atomic)
        print("RSS \(items.count), CORE A* \(items.filter { $0.ccf.core == "A*" }.count), catalog \(catalog.count), parsed dates \(items.filter { $0.deadline_ts != nil }.count)")
    }
}
