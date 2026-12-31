import Foundation

/// What one machine reports. Sizes are in bytes, shares go from 0 to 1.
struct Figures: Equatable {
  var cores: Int
  var loads: [Double]
  var cpu: Double
  var memoryUsed: Double
  var memoryTotal: Double
  var swap: Double
  var disk: Double
  var diskFree: Double
  var uptime: Double
  var temperature: Double?

  /// Work per core. More than 1 means that work has to wait.
  var load: Double { loads[0] / Double(cores) }
  var memory: Double { memoryUsed / memoryTotal }

  // A short spike is no reason to worry. Five minutes of too much work is.
  var isOverloaded: Bool { loads[0] > Double(cores) && loads[1] > Double(cores) }
  var isMemoryLow: Bool { memory >= 0.9 }
  var isDiskLow: Bool { disk >= 0.85 }
  var isHot: Bool { (temperature ?? 0) >= 85 }

  /// Runs on the machine and prints its figures every few seconds, until nobody listens.
  /// Ends after about 10 minutes, because some SSH servers don't notice when an app that was killed is gone.
  static let probe = #"""
    PATH=$PATH:/usr/bin:/bin:/usr/sbin:/sbin
    export LC_ALL=C
    round=0
    while [ $round -lt 120 ]; do
      round=$((round + 1))
      if [ "$(uname)" = Darwin ]; then
        echo "cores $(sysctl -n hw.ncpu)"
        echo "load $(sysctl -n vm.loadavg)"
        echo "memory $(sysctl -n hw.memsize)"
        echo "page $(sysctl -n hw.pagesize)"
        echo "swap $(sysctl -n vm.swapusage)"
        vm_stat
        df -kP /System/Volumes/Data | awk 'NR > 1 { print "disk", $2, $3, $4 }'
        boot=$(sysctl -n kern.boottime | sed 's/^{ sec = \([0-9]*\).*/\1/')
        echo "up $(($(date +%s) - boot))"
        echo "idle $(iostat -n 0 -c 2 -w 2 | tail -n 1 | cut -c7-9)"
      else
        echo "cores $(nproc)"
        echo "load $(cat /proc/loadavg)"
        grep -E '^(Mem(Total|Available)|Swap(Total|Free)):' /proc/meminfo
        # Only local disks. A lost network share would block here.
        df -kP / $(awk '$1 ~ "^/dev/" { print $2 }' /proc/mounts) 2>/dev/null |
          awk 'NR > 1 { print "disk", $2, $3, $4 }'
        echo "up $(cat /proc/uptime)"
        [ ! -r /sys/class/thermal/thermal_zone0/temp ] ||
          echo "temperature $(cat /sys/class/thermal/thermal_zone0/temp)"
        head -n 1 /proc/stat
        sleep 2
        head -n 1 /proc/stat
      fi
      echo end || exit
      sleep 3
    done
    """#

  init(parsing lines: [String]) throws {
    var values: [String: [Double]] = [:]
    var disks: [[Double]] = []
    var counters: [[Double]] = []
    for line in lines {
      // Lines are `name 1 2 3`, or `Name with spaces: 1` from the system's own reports.
      let parts = line.split(separator: line.contains(":") ? ":" : " ", maxSplits: 1)
      guard parts.count == 2 else { continue }
      let numbers = parts[1].matches(of: #/\d+(?:\.\d+)?/#).compactMap { Double($0.output) }
      switch parts[0] {
      case "disk": disks.append(numbers)
      case "cpu": counters.append(numbers)
      default: values[String(parts[0])] = numbers
      }
    }
    func value(_ name: String) throws -> Double {
      guard let value = values[name]?.first else {
        throw Failure("It sent figures this app does not understand.")
      }
      return value
    }

    cores = max(1, Int(try value("cores")))
    loads = Array(values["load", default: []].prefix(3))
    uptime = try value("up")
    temperature = values["temperature"]?.first.map { $0 / 1000 }
    // A machine can mount many volumes. The largest one holds its data.
    guard loads.count == 3, let volume = disks.filter({ $0.count == 3 }).max(by: { $0[0] < $1[0] }),
      volume[0] > 0
    else { throw Failure("It sent figures this app does not understand.") }
    diskFree = volume[2] * 1024
    if values["MemTotal"] != nil {
      memoryTotal = try value("MemTotal") * 1024
      memoryUsed = memoryTotal - (try value("MemAvailable")) * 1024
      swap = ((try? value("SwapTotal")) ?? 0) * 1024 - ((try? value("SwapFree")) ?? 0) * 1024
      // Some space is reserved for root, so used and free don't add up to the size.
      disk = volume[1] / max(1, volume[1] + volume[2])
      guard counters.count == 2, counters.allSatisfy({ $0.count >= 8 }) else {
        throw Failure("It sent figures this app does not understand.")
      }
      let spent = zip(counters[0], counters[1]).prefix(8).map { $1 - $0 }
      // Waiting for a disk is idle time.
      cpu = 1 - (spent[3] + spent[4]) / max(1, spent.reduce(0, +))
    } else {
      let pages =
        try value("Anonymous pages") - ((try? value("Pages purgeable")) ?? 0)
        + value("Pages wired down") + value("Pages occupied by compressor")
      memoryTotal = try value("memory")
      memoryUsed = try pages * value("page")
      swap = (values["swap"]?.dropFirst().first ?? 0) * 1_048_576
      // Volumes on a Mac share one pool, so what others use is taken as well.
      disk = 1 - volume[2] / volume[0]
      cpu = 1 - (try value("idle")) / 100
    }
    guard memoryTotal > 0 else { throw Failure("It sent figures this app does not understand.") }
  }
}

enum Format {
  static func percent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }

  static func size(_ bytes: Double) -> String {
    let value = bytes / 1_073_741_824
    let text = String(format: value < 20 ? "%.1f" : "%.0f", value)
    return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
  }

  static func duration(_ seconds: Double) -> String {
    let hours = Int(seconds / 3600)
    if hours < 1 { return "\(Int(seconds / 60)) min" }
    return hours < 48 ? "\(hours) h" : "\(hours / 24) days"
  }
}
