import Foundation

/// Pure parsers for system vitals command output.
enum VitalsParser {
    /// "System-wide memory free percentage: 86%" → 86.0
    static func memFreePct(fromMemoryPressure text: String) -> Double? {
        for line in text.split(separator: "\n") where line.contains("free percentage") {
            if let pct = line.split(separator: ":").last?
                .trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "%", with: "") {
                return Double(pct)
            }
        }
        return nil
    }

    /// "vm.swapusage: total = 12288.00M  used = 11503.69M  free = 784.31M  (encrypted)" → used bytes
    static func swapUsedBytes(fromSysctl text: String) -> Int64? {
        guard let usedRange = text.range(of: "used = ") else { return nil }
        let rest = text[usedRange.upperBound...]
        guard let mRange = rest.range(of: "M") else { return nil }
        let number = rest[..<mRange.upperBound].replacingOccurrences(of: "M", with: "")
        guard let mb = Double(number.trimmingCharacters(in: .whitespaces)) else { return nil }
        return Int64(mb * 1_048_576)
    }

    /// pmset -g batt:
    ///   Now drawing from 'AC Power' | 'Battery Power'
    ///    -InternalBattery-0 (id=...)  98%; charging; ...
    static func power(fromPmset text: String) -> (onBattery: Bool, pct: Int?) {
        let onBattery = text.contains("'Battery Power'") || text.contains("'UPS Power'")
        var pct: Int? = nil
        for line in text.split(separator: "\n") where line.contains("%") {
            if let semi = line.firstIndex(of: "%") {
                let digitsStart = line[..<semi].reversed().prefix(while: { $0.isNumber })
                if !digitsStart.isEmpty {
                    pct = Int(String(digitsStart.reversed()))
                }
            }
            break
        }
        return (onBattery, pct)
    }
}
