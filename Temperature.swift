import Foundation
import IOKit

// Colour is based on the displayed integer. These bands are descriptive only.
// macOS provides the independent system-wide thermal state.
enum TemperatureBand: Int, CaseIterable, Sendable {
    case green, yellow, orange, red
    init(degrees: Int) {
        switch degrees {
        case ..<60: self = .green
        case ..<75: self = .yellow
        case ..<95: self = .orange
        default: self = .red
        }
    }
    static let legend = "低于 60°C 绿 · 60–74°C 黄 · 75–94°C 橙 · 95°C 起红。热状态由 macOS 独立判断。"
}

// The hottest point is from this same sample, not a historical high.
struct CPUTemperature: Equatable, Sendable {
    let mean: Double
    let hottest: Double
    let count: Int

    init?(_ readings: [Double]) {
        guard let high = readings.max(),
              readings.allSatisfy({ $0.isFinite && $0 > 0 && $0 <= 130 }) else { return nil }
        count = readings.count
        mean = readings.reduce(0, +) / Double(count)
        hottest = high
    }

    var averageBand: TemperatureBand { TemperatureBand(degrees: Int(mean.rounded())) }
    var hottestBand: TemperatureBand { TemperatureBand(degrees: Int(hottest.rounded())) }
    var averageText: String { "\(Int(mean.rounded()))°C" }
    var hottestText: String { "\(Int(hottest.rounded()))°C" }
    var summary: String { "CPU 平均 \(averageText) · 最热 \(hottestText)" }
    var hint: String { "\(count) 个 CPU 测点的平均温度和本次采样中最高的温度。"+TemperatureBand.legend }
}

// Only the base M5 has been checked on hardware. Do not guess sensor names
// from a prefix or interpret the OS thermal state as a temperature.
// Base M5 reference: https://github.com/exelban/stats/pull/3027
final class CPUThermometer {
    static func keys(for chip: String) -> [String] {
        guard chip == "M5" else { return [] }
        return ["Tp00", "Tp04", "Tp0C", "Tp0G", "Tp0X", "Tp0a", "Tp0y", "Tp12", "Tp16", "Tp1E"]
    }

    private let keys = keys(for: Metrics.chip)
    private var device: SMCReader?
    private var retryAfter = 0.0

    func reset() {
        device = nil
        retryAfter = 0
    }

    func read() -> CPUTemperature? {
        let now = ProcessInfo.processInfo.systemUptime
        guard !keys.isEmpty, now >= retryAfter else { return nil }
        if device == nil { device = SMCReader(keys: keys) }
        guard let device, let sample = device.read() else {
            self.device = nil
            retryAfter = now + 10
            return nil
        }
        return sample
    }
}

// One owner per reader. The GUI uses the actor below, never the UI thread.
private final class SMCReader {
    private let connection: io_connect_t
    private let ids: [UInt32]
    // A reader is single-owner. Reuse the two packets across all sensors and ticks.
    private var input = Data(count: 80)
    private var output = Data(count: 80)
    private var readings = [Double]()
    private enum Read: UInt8 { case value = 5, metadata = 9 }

    init?(keys: [String]) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        var port: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &port) == KERN_SUCCESS else { return nil }
        connection = port
        ids = keys.map { $0.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) } }
        readings.reserveCapacity(ids.count)
        for id in ids {
            guard request(.metadata, id),
                  output.withUnsafeBytes({ $0.loadUnaligned(fromByteOffset: 28, as: UInt32.self) }) == 4,
                  output.withUnsafeBytes({ $0.loadUnaligned(fromByteOffset: 32, as: UInt32.self) }) == 0x666c7420 // 'flt '
            else { return nil }
        }
    }

    deinit { IOServiceClose(connection) }

    // AppleSMC's 80-byte key request uses a native-endian FourCC, key info
    // at byte 28, result at 40, operation at 42 and a 32-byte payload at 48.
    private func request(_ op: Read, _ key: UInt32) -> Bool {
        var length = output.count
        input.withUnsafeMutableBytes { bytes in
            bytes.storeBytes(of: key, as: UInt32.self)
            bytes.storeBytes(of: op == .value ? UInt32(4) : 0, toByteOffset: 28, as: UInt32.self)
        }
        input[42] = op.rawValue
        let result = input.withUnsafeBytes { source in
            output.withUnsafeMutableBytes { destination in
                IOConnectCallStructMethod(connection, 2, source.baseAddress, source.count,
                                          destination.baseAddress, &length)
            }
        }
        return result == KERN_SUCCESS && length == 80 && output[40] == 0
    }

    func read() -> CPUTemperature? {
        readings.removeAll(keepingCapacity:true)
        for id in ids {
            guard request(.value, id) else { return nil }
            readings.append(output.withUnsafeBytes { Double($0.loadUnaligned(fromByteOffset: 48, as: Float.self)) })
        }
        return CPUTemperature(readings)
    }
}
