import Foundation

struct Machine: Identifiable, Equatable {
  static let localID = "local"

  let id: String
  var name: String
  var address: String
  var isOnline: Bool
  var lastSeen: Date?
  var figures: Figures?
  /// Why there are no figures.
  var problem: String?
  /// False until the machine has answered since the panel opened.
  var isCurrent = false

  var isLocal: Bool { id == Self.localID }

  static let thisMac = Machine(id: localID, name: "This Mac", address: "", isOnline: true)

  var trouble: String? {
    guard isOnline else { return nil }
    if problem != nil { return "\(name) can’t be read" }
    guard let figures else { return nil }
    if figures.isOverloaded { return "\(name) has too much work" }
    if figures.isMemoryLow { return "\(name) is low on memory" }
    if figures.isDiskLow { return "\(name) is low on storage" }
    if figures.isHot { return "\(name) is hot" }
    return nil
  }

  func offlineText(now: Date = .now) -> String {
    guard let lastSeen else { return "Offline" }
    let days = Int(now.timeIntervalSince(lastSeen) / 86400)
    if days < 1 { return "Offline for less than a day" }
    return "Offline, last seen \(days) \(days == 1 ? "day" : "days") ago"
  }
}

enum Tailnet {
  private struct Status: Decodable {
    let BackendState: String
    let `Self`: Node
    let Peer: [String: Node]?
  }
  private struct Node: Decodable {
    let OS: String
    let DNSName: String
    let Online: Bool?
    let LastSeen: String?
  }

  static func read() async throws -> [Machine] {
    let known = [
      "/usr/local/bin/tailscale", "/opt/homebrew/bin/tailscale",
      "/run/current-system/sw/bin/tailscale", "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
    ]
    guard let path = known.first(where: FileManager.default.isExecutableFile) else {
      throw Failure("The tailscale command was not found.")
    }
    guard let text = try? await Command.output(path, ["status", "--json"], timeout: .seconds(10)) else {
      throw Failure("Tailscale is not answering.")
    }
    return try parse(Data(text.utf8))
  }

  /// This Mac, then the others by name with offline ones last. Phones and Windows are left out.
  static func parse(_ json: Data) throws -> [Machine] {
    guard let status = try? JSONDecoder().decode(Status.self, from: json) else {
      throw Failure("Tailscale is not answering.")
    }
    guard status.BackendState == "Running" else { throw Failure("Tailscale is off.") }
    func machine(_ node: Node, isLocal: Bool) -> Machine? {
      let address = node.DNSName.hasSuffix(".") ? String(node.DNSName.dropLast()) : node.DNSName
      guard ["linux", "macOS"].contains(node.OS), let name = address.split(separator: ".").first else {
        return nil
      }
      return Machine(
        id: isLocal ? Machine.localID : address, name: String(name), address: address,
        isOnline: isLocal || node.Online == true, lastSeen: date(node.LastSeen))
    }
    let peers = (status.Peer ?? [:]).values.compactMap { machine($0, isLocal: false) }
      .sorted { $0.isOnline != $1.isOnline ? $0.isOnline : $0.name < $1.name }
    return [machine(status.`Self`, isLocal: true) ?? .thisMac] + peers
  }

  /// Tailscale reports the year 1 when it doesn't know.
  private static func date(_ text: String?) -> Date? {
    guard let text, let date = try? Date(text.prefix(19) + "Z", strategy: .iso8601) else { return nil }
    return date.timeIntervalSince1970 > 0 ? date : nil
  }
}
