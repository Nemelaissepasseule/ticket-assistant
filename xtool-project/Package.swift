// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "TicketAssistant",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "TicketAssistant", targets: ["TicketAssistant"])],
    targets: [.target(name: "TicketAssistant")]
)
