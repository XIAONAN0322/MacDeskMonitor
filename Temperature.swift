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

// Temperature probes are not CPU core IDs. Keep each model's allowlist
// separate, including the case-sensitive four-character names. See NOTICE.md.
final class CPUThermometer {
    static func keys(for chip: String) -> [String] {
        let probes: String
        switch Metrics.modelName(chip) {
        case "M1", "M1 Pro", "M1 Max":
            probes = "Tp01 Tp05 Tp0D Tp0H Tp0L Tp0P Tp0X Tp0b Tp09 Tp0T"
        case "M2", "M2 Pro", "M2 Max":
            probes = "Tp01 Tp05 Tp09 Tp0D Tp0X Tp0b Tp0f Tp0j Tp1h Tp1t Tp1p Tp1l"
        case "M3", "M3 Pro", "M3 Max":
            probes = "Tf04 Tf09 Tf0A Tf0B Tf0D Tf0E Tf44 Tf49 Tf4A Tf4B Tf4D Tf4E Te05 Te0L Te0P Te0S"
        case "M4", "M4 Pro", "M4 Max":
            probes = "Tp01 Tp05 Tp09 Tp0D Tp0V Tp0Y Tp0b Tp0e Te05 Te0S Te09 Te0H"
        case "M5":
            probes = "Tp00 Tp04 Tp0C Tp0G Tp0X Tp0a Tp0y Tp12 Tp16 Tp1E"
        case "M5 Pro", "M5 Max":
            probes = "Tp00 Tp04 Tp08 Tp0C Tp0G Tp0K Tp0O Tp0R Tp0U Tp0X Tp0a Tp0d Tp0g Tp0j Tp0m Tp0p Tp0u Tp0y"
        case "M6":
            probes = "Tp07 Tp09 Tp0j Tp0g Tp0I Tp0E Tp0L Tp0G Tp0d Tp05 Tp0m Tp0b Te07 Te08 Te09 Te0c Te0h Te0i"
        default:
            return []
        }
        return probes.components(separatedBy: " ")
    }

    // Require a minimum of four probes and a majority of the ones detected.
    // A missing or stale sensor must not turn into a zero-degree observation.
    static func sample(_ ids: [UInt32], buffer: inout [Double],
                       read: (UInt32) -> Double?) -> CPUTemperature? {
        buffer.removeAll(keepingCapacity: true)
        for id in ids {
            if let t = read(id), t.isFinite, t > 0, t <= 130 {buffer.append(t)}
        }
        guard buffer.count >= 4, buffer.count > ids.count / 2 else {return nil}
        return CPUTemperature(buffer)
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
            retryAfter = now + 60
            return nil
        }
        return sample
    }
}

// One owner per reader. The GUI uses the actor below, never the UI thread.
final class SMCReader {
    private let connection: io_connect_t
    private var ids = [UInt32]()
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
        ids.reserveCapacity(keys.count)
        for key in keys where key.utf8.count == 4 {
            let id = key.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            guard request(.metadata, id),
                  output.withUnsafeBytes({ $0.loadUnaligned(fromByteOffset: 28, as: UInt32.self) }) == 4,
                  output.withUnsafeBytes({ $0.loadUnaligned(fromByteOffset: 32, as: UInt32.self) }) == 0x666c7420
            else { continue }
            ids.append(id)
        }
        guard !ids.isEmpty else { return nil }
        readings.reserveCapacity(ids.count)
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

    private func value(_ id: UInt32) -> Double? {
        guard request(.value, id) else { return nil }
        return output.withUnsafeBytes { Double($0.loadUnaligned(fromByteOffset: 48, as: Float.self)) }
    }
    func read() -> CPUTemperature? {
        CPUThermometer.sample(ids, buffer: &readings, read: value)
    }
    func systemWatts() -> Double? {
        guard ids.count == 1, ids[0] == 0x50535452, let w = value(ids[0]),
              w.isFinite, w > 0, w < 1000 else {return nil}
        return w
    }
}
