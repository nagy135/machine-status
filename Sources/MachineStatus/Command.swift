import Foundation

struct Failure: Error, CustomStringConvertible, Equatable {
  let description: String
  init(_ description: String) { self.description = description }
}

enum Command {
  /// Runs a program and gives its output line by line as it arrives. Cancelling the task ends the program.
  static func lines(_ path: String, _ arguments: [String], input: String = "")
    -> AsyncThrowingStream<String, Error>
  {
    AsyncThrowingStream { continuation in
      let process = Process()
      let (stdin, stdout, stderr) = (Pipe(), Pipe(), Pipe())
      process.executableURL = URL(fileURLWithPath: path)
      process.arguments = arguments
      process.standardInput = stdin
      process.standardOutput = stdout
      process.standardError = stderr

      // Each reader has its own buffer, and is only called from one queue at a time.
      let output = LineReader { continuation.yield($0) }
      var lastError = ""
      let errors = LineReader { if !$0.isEmpty { lastError = $0 } }
      let done = DispatchGroup()
      for (pipe, reader) in [(stdout, output), (stderr, errors)] {
        done.enter()
        pipe.fileHandleForReading.readabilityHandler = { handle in
          let data = handle.availableData
          reader.read(data)
          if data.isEmpty {
            handle.readabilityHandler = nil
            done.leave()
          }
        }
      }
      done.enter()
      process.terminationHandler = { _ in done.leave() }

      do { try process.run() } catch {
        for pipe in [stdout, stderr] { pipe.fileHandleForReading.readabilityHandler = nil }
        continuation.finish(throwing: Failure("Cannot start \(path)."))
        return
      }
      continuation.onTermination = { reason in
        if case .cancelled = reason { process.terminate() }
      }
      done.notify(queue: .global()) {
        if process.terminationStatus == 0 {
          continuation.finish()
        } else {
          continuation.finish(throwing: Failure(lastError.isEmpty ? "The connection ended." : lastError))
        }
      }
      try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
      try? stdin.fileHandleForWriting.close()
    }
  }

  /// Runs a program to its end and gives everything it printed.
  static func output(_ path: String, _ arguments: [String], timeout: Duration) async throws -> String {
    try await withThrowingTaskGroup(of: String.self) { group in
      group.addTask {
        var text = ""
        for try await line in lines(path, arguments) { text += line + "\n" }
        return text
      }
      group.addTask {
        try await Task.sleep(for: timeout)
        throw Failure("It did not answer in time.")
      }
      defer { group.cancelAll() }
      return try await group.next()!
    }
  }
}

private final class LineReader {
  private var buffer = Data()
  private let found: (String) -> Void

  init(_ found: @escaping (String) -> Void) { self.found = found }

  /// Empty data means the end, so what is left is the last line.
  func read(_ data: Data) {
    buffer.append(data)
    while let end = buffer.firstIndex(of: UInt8(ascii: "\n")) {
      found(String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self)
        .trimmingCharacters(in: .controlCharacters))
      buffer.removeSubrange(buffer.startIndex...end)
    }
    if data.isEmpty, !buffer.isEmpty { found(String(decoding: buffer, as: UTF8.self)) }
  }
}
