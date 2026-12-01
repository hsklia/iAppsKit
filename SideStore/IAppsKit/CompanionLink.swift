import Foundation

/// Version 1 contains an opaque request identifier and a bounded outcome only.
/// A callback never authorizes an install, carries credentials or selects a URL.
struct CompanionLink: Equatable {
    enum Status: String { case ready, cancelled, failed }
    let request: UUID
    let status: Status?
    init(request: UUID, status: Status? = nil) { self.request = request; self.status = status }
    init?(url: URL, callback: Bool) {
        guard url.absoluteString.utf8.count < 256,
              let p = URLComponents(url: url, resolvingAgainstBaseURL: false),
              p.scheme == (callback ? "iappskit" : "meloharbor"), p.host == "connection",
              p.user == nil, p.password == nil, p.port == nil,
              p.path.isEmpty, p.fragment == nil,
              let items = p.queryItems, items.count == (callback ? 2 : 1),
              Set(items.map(\.name)) == (callback ? Set(["request", "status"]) : Set(["request"])),
              let raw = items.first(where: { $0.name == "request" })?.value,
              let id = UUID(uuidString: raw), raw == id.uuidString.lowercased() else { return nil }
        let status = items.first(where: { $0.name == "status" })?.value.flatMap(Status.init(rawValue:))
        guard !callback || status != nil else { return nil }
        self.init(request: id, status: status)
    }
    var url: URL {
        var p = URLComponents()
        p.scheme = status == nil ? "meloharbor" : "iappskit"; p.host = "connection"
        p.queryItems = [.init(name: "request", value: request.uuidString.lowercased())]
        if let status { p.queryItems?.append(.init(name: "status", value: status.rawValue)) }
        return p.url!
    }
}
