import Foundation
let id = UUID(uuidString: "a0c24723-6005-421e-98d2-aa4d21acb6b0")!
let request = CompanionLink(request: id)
precondition(CompanionLink(url: request.url, callback: false) == request)
let response = CompanionLink(request: id, status: .ready)
precondition(CompanionLink(url: response.url, callback: true) == response)
for raw in [
    "meloharbor://connection?request=\(id.uuidString.lowercased())&request=\(id.uuidString.lowercased())",
    "meloharbor://connection?request=\(id.uuidString)",
    "meloharbor://connection?request=\(id.uuidString.lowercased())&callback=https://evil.test",
    "meloharbor://user@connection?request=\(id.uuidString.lowercased())",
    "meloharbor://connection:443?request=\(id.uuidString.lowercased())",
    "meloharbor://connection/extra?request=\(id.uuidString.lowercased())",
    "meloharbor://connection?request=\(id.uuidString.lowercased())#extra"
] { precondition(CompanionLink(url: URL(string: raw)!, callback: false) == nil) }
precondition(CompanionLink(url: URL(string: "iappskit://connection?request=\(id.uuidString.lowercased())&status=install")!, callback: true) == nil)
print("Companion protocol: round trips and malformed/duplicate callback rejection passed")
