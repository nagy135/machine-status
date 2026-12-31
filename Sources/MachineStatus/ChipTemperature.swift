import Foundation

// macOS has no public way to read the chip's temperature without root. These functions
// are in IOKit but not in its headers.
@_silgen_name("IOHIDEventSystemClientCreate")
private func createClient(_ allocator: CFAllocator?) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDEventSystemClientSetMatching")
private func setMatching(_ client: CFTypeRef, _ matching: CFDictionary) -> Int32
@_silgen_name("IOHIDEventSystemClientCopyServices")
private func copyServices(_ client: CFTypeRef) -> Unmanaged<CFArray>?
@_silgen_name("IOHIDServiceClientCopyProperty")
private func copyProperty(_ service: CFTypeRef, _ key: CFString) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDServiceClientCopyEvent")
private func copyEvent(_ service: CFTypeRef, _ type: Int64, _ options: Int32, _ timestamp: Int64)
  -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDEventGetFloatValue")
private func floatValue(_ event: CFTypeRef, _ field: Int32) -> Double

enum ChipTemperature {
  /// The hottest spot of this Mac's chip in °C. Nil on Macs that don't have these sensors.
  /// Takes about 0.1 s, so keep it off the main thread.
  static func read() -> Double? {
    let temperatureEvent: Int64 = 15
    guard let client = createClient(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
    _ = setMatching(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
    guard let services = copyServices(client)?.takeRetainedValue() as [AnyObject]? else { return nil }
    return services.compactMap { service -> Double? in
      guard let name = copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String,
        name.contains("tdie"),
        let event = copyEvent(service, temperatureEvent, 0, 0)?.takeRetainedValue()
      else { return nil }
      let value = floatValue(event, Int32(temperatureEvent << 16))
      // Unused sensors report values far below zero.
      return (1..<150).contains(value) ? value : nil
    }.max()
  }
}
