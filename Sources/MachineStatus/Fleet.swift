import Foundation

/// Keeps one connection to each machine while the panel is open.
@MainActor
final class Fleet: ObservableObject {
  @Published private(set) var machines: [Machine] = []
  @Published private(set) var problem: String?
  private var watcher: Task<Void, Never>?
  private var feeds: [String: Task<Void, Never>] = [:]
  private var addresses: [String: String] = [:]

  nonisolated static let settings = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".config/machine-status/machines.json")

  init(machines: [Machine] = []) { self.machines = machines }

  func start() {
    guard watcher == nil else { return }
    watcher = Task {
      while !Task.isCancelled {
        var (found, problem) = ([Machine.thisMac], String?.none)
        do {
          found = try await Tailnet.read()
          addresses = try Self.readSettings()
        } catch { problem = "\(error)" }
        if Task.isCancelled { return }
        update(found, problem: problem)
        try? await Task.sleep(for: .seconds(10))
      }
    }
  }

  func stop() {
    watcher?.cancel()
    watcher = nil
    feeds.values.forEach { $0.cancel() }
    feeds = [:]
    // Old figures stay as a placeholder for the next time.
    for index in machines.indices { machines[index].isCurrent = false }
  }

  var isUpdating: Bool { machines.isEmpty || machines.contains { $0.isOnline && !$0.isCurrent } }

  var headline: String {
    if let problem { return problem }
    let troubles = machines.compactMap(\.trouble)
    if troubles.count > 1 { return "\(troubles.count) machines need attention" }
    return troubles.first ?? (isUpdating ? "Updating…" : "All fine")
  }

  private static func readSettings() throws -> [String: String] {
    guard let data = try? Data(contentsOf: settings) else { return [:] }
    guard let addresses = try? JSONDecoder().decode([String: String].self, from: data) else {
      throw Failure("machines.json is not valid.")
    }
    return addresses
  }

  private func update(_ found: [Machine], problem: String?) {
    self.problem = problem
    machines = found.map { machine in
      guard machine.isOnline, let old = machines.first(where: { $0.id == machine.id }) else { return machine }
      var machine = machine
      (machine.figures, machine.problem, machine.isCurrent) = (old.figures, old.problem, old.isCurrent)
      return machine
    }
    let online = Set(machines.filter(\.isOnline).map(\.id))
    for (id, feed) in feeds where !online.contains(id) {
      feed.cancel()
      feeds[id] = nil
    }
    for machine in machines where machine.isOnline && feeds[machine.id] == nil {
      let address = addresses[machine.name] ?? machine.address
      feeds[machine.id] = Task { await follow(machine.id, at: address) }
    }
  }

  private func follow(_ id: String, at address: String) async {
    while !Task.isCancelled {
      let output =
        id == Machine.localID
        ? Command.lines("/bin/sh", ["-s"], input: Figures.probe)
        : Command.lines("/usr/bin/ssh", Self.ssh(address), input: Figures.probe)
      do {
        var lines: [String] = []
        var hasReported = false
        for try await line in output {
          if line == "end" {
            var figures = try Figures(parsing: lines)
            if id == Machine.localID {
              figures.temperature = await Task.detached { ChipTemperature.read() }.value
            }
            set(id, .success(figures))
            lines = []
            hasReported = true
          } else {
            lines.append(line)
          }
        }
        // The probe ends by itself after a while. Start the next one right away.
        if hasReported { continue }
        set(id, .failure(Failure("The connection ended.")))
      } catch { set(id, .failure(error)) }
      try? await Task.sleep(for: .seconds(5))
    }
  }

  /// Never asks for a password and never accepts an unknown host. Notices a lost connection within 10 seconds.
  nonisolated static func ssh(_ address: String) -> [String] {
    [
      "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-o", "ClearAllForwardings=yes",
      "-o", "ServerAliveInterval=3", "-o", "ServerAliveCountMax=3", "--", address, "sh -s",
    ]
  }

  private func set(_ id: String, _ result: Result<Figures, Error>) {
    // The last lines of a cancelled connection can still arrive.
    guard !Task.isCancelled, let index = machines.firstIndex(where: { $0.id == id }) else { return }
    machines[index].isCurrent = true
    switch result {
    case .success(let figures): (machines[index].figures, machines[index].problem) = (figures, nil)
    case .failure(let error): (machines[index].figures, machines[index].problem) = (nil, "\(error)")
    }
  }
}
