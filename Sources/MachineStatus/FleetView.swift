import SwiftUI

struct FleetView: View {
  static let width: CGFloat = 418
  @ObservedObject var fleet: Fleet
  var resized: (CGFloat) -> Void = { _ in }
  @State private var opened: Set<String> = []

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        HStack(alignment: .firstTextBaseline) {
          Text("Machines").font(.system(size: 15, weight: .semibold))
          Spacer()
          Text(fleet.headline).font(.system(size: 12)).foregroundStyle(.secondary)
          RefreshRing(start: fleet.refreshedAt).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
        }
        .padding(.bottom, 10)
        HStack(spacing: 4) {
          Spacer()
          ForEach(["CPU", "Memory", "Storage", "Temp"], id: \.self) { Text($0).frame(width: Row.column) }
        }
        .font(.system(size: 12)).foregroundStyle(.secondary)
        .padding(.bottom, 6)
        .accessibilityHidden(true)
        ForEach(fleet.machines) { machine in
          Divider()
          Row(machine: machine, isOpen: opened.contains(machine.id)) {
            opened.formSymmetricDifference([machine.id])
          }
        }
      }
      .padding(16)
      .onGeometryChange(for: CGFloat.self, of: \.size.height) { resized($0) }
    }
    .scrollBounceBehavior(.basedOnSize)
    .scrollIndicators(.never)
    .frame(width: Self.width)
    .background(.regularMaterial, in: .rect(cornerRadius: 16))
    .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.12)) }
    .clipShape(.rect(cornerRadius: 16))
    .focusEffectDisabled()
  }
}

/// Fills up until the next refresh. Turns while the first figures are on their way.
private struct RefreshRing: View {
  let start: Date?

  var body: some View {
    Group {
      if let start {
        TimelineView(.animation(minimumInterval: 1 / 20)) { context in
          let share = context.date.timeIntervalSince(start) / Fleet.interval
          ZStack {
            Circle().stroke(.primary.opacity(0.13), lineWidth: 3)
            Circle().trim(from: 0, to: min(1, max(0, share)))
              .stroke(.primary.opacity(0.75), style: .init(lineWidth: 3, lineCap: .round))
              .rotationEffect(.degrees(-90))
          }
          .padding(1.5)
        }
      } else {
        ProgressView().controlSize(.small)
      }
    }
    .frame(width: 18, height: 18)
    .accessibilityHidden(true)
  }
}

private struct Row: View {
  static let column: CGFloat = 62
  let machine: Machine
  let isOpen: Bool
  let toggle: () -> Void

  var body: some View {
    if let figures = machine.figures {
      Button(action: toggle) {
        VStack(alignment: .leading, spacing: 10) {
          HStack(spacing: 4) {
            name
            Spacer(minLength: 0)
            Metric(name: "CPU", share: figures.cpu, isWarning: figures.isOverloaded)
            Metric(name: "Memory", share: figures.memory, isWarning: figures.isMemoryLow)
            Metric(name: "Storage", share: figures.disk, isWarning: figures.isDiskLow)
            if let temperature = figures.temperature {
              // A full pie is 100 °C.
              Metric(
                name: "Temperature", share: temperature / 100, isWarning: figures.isHot,
                text: "\(Int(temperature.rounded()))°")
            } else {
              Text("–").foregroundStyle(.secondary).frame(width: Self.column)
                .accessibilityLabel("No temperature")
            }
          }
          if isOpen { Facts(figures: figures) }
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .opacity(machine.isCurrent ? 1 : 0.45)
      .accessibilityHint(isOpen ? "Hides details" : "Shows details")
    } else {
      HStack(alignment: .firstTextBaseline) {
        name
        Spacer()
        Text(machine.isOnline ? machine.problem ?? "Connecting…" : machine.offlineText())
          .font(.system(size: 12)).multilineTextAlignment(.trailing)
      }
      .foregroundStyle(.secondary)
      .padding(.vertical, 10)
    }
  }

  private var name: some View { Text(machine.name).font(.system(size: 13, weight: .semibold)) }
}

private struct Metric: View {
  let name: String
  let share: Double
  let isWarning: Bool
  var text: String?

  var body: some View {
    VStack(spacing: 3) {
      ZStack {
        Circle().fill(.primary.opacity(0.13))
        Wedge(share: min(1, max(0, share))).fill(isWarning ? Color.orange : .blue)
      }
      .frame(width: 34, height: 34)
      .animation(.smooth, value: share)
      HStack(spacing: 3) {
        if isWarning {
          Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)).foregroundStyle(.orange)
        }
        Text(label).font(.system(size: 12, weight: .medium)).monospacedDigit()
      }
    }
    .frame(width: Row.column)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(name) \(label)\(isWarning ? ", warning" : "")")
  }

  private var label: String { text ?? Format.percent(share) }
}

struct Wedge: Shape {
  var share: Double
  var animatableData: Double {
    get { share }
    set { share = newValue }
  }

  func path(in rect: CGRect) -> Path {
    if share >= 1 { return Path(ellipseIn: rect) }
    let center = CGPoint(x: rect.midX, y: rect.midY)
    return Path { path in
      path.move(to: center)
      path.addArc(
        center: center, radius: rect.width / 2, startAngle: .degrees(-90),
        endAngle: .degrees(-90 + 360 * share), clockwise: false)
      path.closeSubpath()
    }
  }
}

private struct Facts: View {
  let figures: Figures

  var body: some View {
    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 3) {
      fact("Load, 1, 5 and 15 min", figures.loads.map { String(format: "%.1f", $0) }.joined(separator: "  "))
      fact("Cores", "\(figures.cores)")
      fact("Memory", "\(Format.size(figures.memoryUsed)) of \(Format.size(figures.memoryTotal)) GiB")
      fact("Swap", "\(Format.size(figures.swap)) GiB")
      fact("Storage", "\(Format.size(figures.diskFree)) GiB free")
      fact("Up", Format.duration(figures.uptime))
    }
    .font(.system(size: 12))
    .monospacedDigit()
  }

  private func fact(_ name: String, _ value: String) -> some View {
    GridRow {
      Text(name).foregroundStyle(.secondary)
      Text(value)
    }
  }
}
