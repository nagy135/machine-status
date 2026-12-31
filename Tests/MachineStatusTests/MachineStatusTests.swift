import XCTest

@testable import MachineStatus

final class MachineStatusTests: XCTestCase {
  private func linux(fiveMinutes: String, isBusy: Bool = false) -> [String] {
    """
    cores 4
    load 5.50 \(fiveMinutes) 3.40 2/1131 577194
    MemTotal:        8000000 kB
    MemAvailable:    2000000 kB
    SwapTotal:       4194304 kB
    SwapFree:        2097152 kB
    disk 202996 202996 0
    disk 122944860 70000000 30000000
    up 14283016.17 47439499.39
    temperature 57300
    cpu  1000 0 500 8000 200 0 0 0 0 0
    cpu  1050 0 500 \(isBusy ? "8000 200" : "8040 210") 0 0 0 0 0
    """.components(separatedBy: "\n")
  }

  func testLinux() throws {
    let figures = try Figures(parsing: linux(fiveMinutes: "4.60"))
    XCTAssertEqual(figures.cpu, 0.5, accuracy: 0.001, "Waiting for a disk is idle time")
    XCTAssertEqual(figures.disk, 0.7, accuracy: 0.001, "The largest volume counts")
    XCTAssertEqual(figures.memory, 0.75, accuracy: 0.001)
    XCTAssertEqual(Format.size(figures.swap), "2")
    XCTAssertEqual(figures.temperature, 57.3)
    XCTAssertFalse(figures.isHot)
    XCTAssertFalse(figures.isOverloaded, "Work that waits for a disk leaves the CPU free")
    let busy = try Figures(parsing: linux(fiveMinutes: "4.60", isBusy: true))
    XCTAssertEqual(Format.percent(busy.cpu), "100%")
    XCTAssertTrue(busy.isOverloaded)
    XCTAssertFalse(
      try Figures(parsing: linux(fiveMinutes: "3.90", isBusy: true)).isOverloaded, "A short spike is no warning")
  }

  func testMac() throws {
    let figures = try Figures(
      parsing: """
        cores 15
        load { 2.28 3.54 3.72 }
        memory 25769803776
        page 16384
        swap total = 15360.00M  used = 2048.00M  free = 1309.75M  (encrypted)
        Mach Virtual Memory Statistics: (page size of 16384 bytes)
        Pages wired down:                             300000.
        Pages purgeable:                               50000.
        Anonymous pages:                              650000.
        Pages occupied by compressor:                 100000.
        disk 971298980 732294580 106431724
        up 518400
        idle  94
        """.components(separatedBy: "\n"))
    XCTAssertEqual(figures.loads, [2.28, 3.54, 3.72])
    XCTAssertEqual(figures.cpu, 0.06, accuracy: 0.001)
    XCTAssertEqual(figures.memoryUsed, 1_000_000 * 16384)
    XCTAssertEqual(Format.size(figures.swap), "2")
    XCTAssertTrue(figures.isDiskLow)
  }

  func testIncompleteFiguresFail() {
    XCTAssertThrowsError(try Figures(parsing: ["cores 4", "load 1 1 1"]))
    XCTAssertThrowsError(try Figures(parsing: linux(fiveMinutes: "1").dropLast()))
  }

  func testTailnet() throws {
    let json = """
      {"BackendState":"Running","Self":{"OS":"macOS","DNSName":"mac.example.ts.net.","Online":true},"Peer":{
      "a":{"OS":"linux","DNSName":"away.example.ts.net.","Online":false,"LastSeen":"2026-01-01T10:00:00.1Z"},
      "b":{"OS":"linux","DNSName":"pi.example.ts.net.","Online":true,"LastSeen":"0001-01-01T00:00:00Z"},
      "c":{"OS":"iOS","DNSName":"phone.example.ts.net.","Online":true}}}
      """
    let machines = try Tailnet.parse(Data(json.utf8))
    XCTAssertEqual(machines.map(\.name), ["mac", "pi", "away"])
    XCTAssertTrue(machines[0].isLocal)
    XCTAssertEqual(machines[1].address, "pi.example.ts.net")
    XCTAssertNil(machines[1].lastSeen)
    let now = try XCTUnwrap(machines[2].lastSeen).addingTimeInterval(3 * 86400)
    XCTAssertEqual(machines[2].offlineText(now: now), "Offline, last seen 3 days ago")
    XCTAssertThrowsError(
      try Tailnet.parse(Data(json.replacingOccurrences(of: "Running", with: "Stopped").utf8))
    ) { XCTAssertEqual("\($0)", "Tailscale is off.") }
  }

  @MainActor func testHeadline() throws {
    var pi = Machine(id: "pi", name: "pi", address: "pi", isOnline: true, isCurrent: true)
    pi.figures = try Figures(parsing: linux(fiveMinutes: "4.60", isBusy: true))
    XCTAssertEqual(Fleet(machines: [pi]).headline, "pi has too much work")
    var locked = pi
    (locked.figures, locked.problem) = (nil, "Permission denied.")
    XCTAssertEqual(Fleet(machines: [pi, locked]).headline, "2 machines need attention")
    pi.figures = try Figures(parsing: linux(fiveMinutes: "3"))
    XCTAssertEqual(Fleet(machines: [pi]).headline, "All fine")
    pi.figures?.temperature = 88
    XCTAssertEqual(Fleet(machines: [pi]).headline, "pi is hot")
    pi.figures?.temperature = nil
    pi.isCurrent = false
    XCTAssertEqual(Fleet(machines: [pi]).headline, "Updating…")
  }

  func testCommandStreamsAndReportsErrors() async throws {
    var lines: [String] = []
    for try await line in Command.lines("/bin/sh", ["-c", "echo one; echo two"]) { lines.append(line) }
    XCTAssertEqual(lines, ["one", "two"])
    do {
      for try await _ in Command.lines("/bin/sh", ["-c", "echo Nope. >&2; exit 3"]) {}
      XCTFail("It should fail")
    } catch { XCTAssertEqual("\(error)", "Nope.") }
  }

  func testCommandTimesOut() async {
    let start = Date()
    do {
      _ = try await Command.output("/bin/sleep", ["30"], timeout: .milliseconds(200))
      XCTFail("It should time out")
    } catch { XCTAssertEqual("\(error)", "It did not answer in time.") }
    XCTAssertLessThan(Date().timeIntervalSince(start), 5)
  }

  /// Reads this Mac twice through the real probe.
  func testProbeAnswersAndEndsWithItsInput() async throws {
    let input = Pipe()
    let ask = { try input.fileHandleForWriting.write(contentsOf: Data("\n".utf8)) }
    var reports = 0
    var lines: [String] = []
    try ask()
    for try await line in Command.lines("/bin/sh", ["-c", Figures.probe], input: input) {
      if line == "end" {
        _ = try Figures(parsing: lines)
        lines = []
        reports += 1
        if reports == 1 { try ask() } else { try input.fileHandleForWriting.close() }
      } else {
        lines.append(line)
      }
    }
    XCTAssertEqual(reports, 2)
  }

  /// The probe has to survive the quotes on its way through SSH.
  func testProbeArrivesUnchanged() async throws {
    let command = try XCTUnwrap(Fleet.ssh("pi").last)
    var lines: [String] = []
    let print = command.replacingOccurrences(of: "exec sh -c", with: "printf %s")
    for try await line in Command.lines("/bin/sh", ["-c", print]) { lines.append(line) }
    XCTAssertEqual(lines.joined(separator: "\n"), Figures.probe)
  }
}
