import Foundation

/// Keeps one connection to each machine while the panel is open.
@MainActor
final class Fleet: ObservableObject {
  @Published private(set) var machines: [Machine] = []
  @Published private(set) var problem: String?
  /// When the figures last changed. Nil until the first ones are in.
  @Published private(set) var refreshedAt: Date?
  nonisolated static let interval: TimeInterval = 5

  private var watcher: Task<Void, Never>?
  private var feeds: [String: Task<Void, Never>] = [:]
  /// A line sent here asks a machine for its figures.
  private var inputs: [String: FileHandle] = [:]
  private var asked: Set<String> = []
  // Answers wait here, so that all machines change together at the next refresh.
  private var answers: [String: Result<Figures, Error>] = [:]
  private var network: Network?
  private var isReadingNetwork = false

  private struct Network {
    var machines = [Machine.thisMac]
    var addresses: [String: String] = [:]
    var problem: String?
  }

  nonisolated static let settings = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".config/machine-status/machines.json")

  init(machines: [Machine] = []) { self.machines = machines }

  func start() {
    guard watcher == nil else { return }
    watcher = Task {
      let network = await Self.readNetwork()
      if Task.isCancelled { return }
      update(network)
      // Show the first figures as they come in, but don't let a slow machine hold up the rest.
      let deadline = Date.now.addingTimeInterval(Self.interval)
      while isUpdating, Date.now < deadline, !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(100))
      }
      while !Task.isCancelled {
        refresh()
        try? await Task.sleep(for: .seconds(Self.interval))
      }
    }
  }

  private func refresh() {
    if let network { update(network) }
    network = nil
    for (id, answer) in answers { show(answer, for: id) }
    answers = [:]
    refreshedAt = .now
    inputs.keys.forEach(ask)
    guard !isReadingNetwork else { return }
    isReadingNetwork = true
    Task {
      network = await Self.readNetwork()
      isReadingNetwork = false
    }
  }

  /// A machine that is still busy with the last question doesn't get another one.
  private func ask(_ id: String) {
    guard let input = inputs[id], asked.insert(id).inserted else { return }
    try? input.write(contentsOf: Data("\n".utf8))
  }

  func stop() {
    watcher?.cancel()
    watcher = nil
    feeds.values.forEach { $0.cancel() }
    feeds = [:]
    inputs = [:]
    asked = []
    answers = [:]
    network = nil
    refreshedAt = nil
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

  nonisolated private static func readNetwork() async -> Network {
    var network = Network()
    do {
      network.machines = try await Tailnet.read()
      network.addresses = try readSettings()
    } catch { network.problem = "\(error)" }
    return network
  }

  nonisolated private static func readSettings() throws -> [String: String] {
    guard let data = try? Data(contentsOf: settings) else { return [:] }
    guard let addresses = try? JSONDecoder().decode([String: String].self, from: data) else {
      throw Failure("machines.json is not valid.")
    }
    return addresses
  }

  private func update(_ network: Network) {
    problem = network.problem
    machines = network.machines.map { machine in
      guard machine.isOnline, let old = machines.first(where: { $0.id == machine.id }) else { return machine }
      var machine = machine
      (machine.figures, machine.problem, machine.isCurrent) = (old.figures, old.problem, old.isCurrent)
      return machine
    }
    let online = Set(machines.filter(\.isOnline).map(\.id))
    for (id, feed) in feeds where !online.contains(id) {
      feed.cancel()
      (feeds[id], inputs[id], answers[id]) = (nil, nil, nil)
      asked.remove(id)
    }
    for machine in machines where machine.isOnline && feeds[machine.id] == nil {
      let address = network.addresses[machine.name] ?? machine.address
      feeds[machine.id] = Task { await follow(machine.id, at: address) }
    }
  }

  private func follow(_ id: String, at address: String) async {
    while !Task.isCancelled {
      let input = Pipe()
      // Writing to a machine that is gone must not end the app.
      _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
      let output =
        id == Machine.localID
        ? Command.lines("/bin/sh", ["-c", Figures.probe], input: input)
        : Command.lines("/usr/bin/ssh", Self.ssh(address), input: input)
      inputs[id] = input.fileHandleForWriting
      asked.remove(id)
      ask(id)
      do {
        var lines: [String] = []
        for try await line in output {
          if line == "end" {
            var figures = try Figures(parsing: lines)
            if id == Machine.localID {
              figures.temperature = await Task.detached { ChipTemperature.read() }.value
            }
            receive(.success(figures), from: id)
            lines = []
          } else {
            lines.append(line)
          }
        }
        receive(.failure(Failure("The connection ended.")), from: id)
      } catch { receive(.failure(error), from: id) }
      if Task.isCancelled { return }
      inputs[id] = nil
      try? await Task.sleep(for: .seconds(5))
    }
  }

  /// Never asks for a password and never accepts an unknown host. Notices a lost connection within 10 seconds.
  nonisolated static func ssh(_ address: String) -> [String] {
    let probe = Figures.probe.replacingOccurrences(of: "'", with: #"'\''"#)
    return [
      "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-o", "ClearAllForwardings=yes",
      "-o", "ServerAliveInterval=3", "-o", "ServerAliveCountMax=3", "--", address, "exec sh -c '\(probe)'",
    ]
  }

  private func receive(_ answer: Result<Figures, Error>, from id: String) {
    // The last lines of a cancelled connection can still arrive.
    guard !Task.isCancelled, let machine = machines.first(where: { $0.id == id }) else { return }
    asked.remove(id)
    if machine.isCurrent { answers[id] = answer } else { show(answer, for: id) }
  }

  private func show(_ answer: Result<Figures, Error>, for id: String) {
    guard let index = machines.firstIndex(where: { $0.id == id }) else { return }
    machines[index].isCurrent = true
    switch answer {
    case .success(let figures): (machines[index].figures, machines[index].problem) = (figures, nil)
    case .failure(let error): (machines[index].figures, machines[index].problem) = (nil, "\(error)")
    }
  }
}
