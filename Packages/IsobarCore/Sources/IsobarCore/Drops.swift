import Foundation

public enum DropCalculator {
    /// Pressure drop (hPa, >= 0) at `index`: the highest pressure within the trailing
    /// `windowHours` (by timestamp, same segment) minus the pressure at `index`.
    public static func drop(at index: Int, windowHours: Int, in series: [PressurePoint]) -> Double {
        precondition(series.indices.contains(index), "index out of range")
        let current = series[index]
        let cutoff = current.date.addingTimeInterval(-Double(windowHours) * 3600)
        var peak = current.hPa
        var i = index - 1
        while i >= 0 {
            let p = series[i]
            if p.segment != current.segment || p.date < cutoff { break }
            peak = max(peak, p.hPa)
            i -= 1
        }
        return max(0, peak - current.hPa)
    }

    public static func drops(windowHours: Int, in series: [PressurePoint]) -> [Double] {
        series.indices.map { drop(at: $0, windowHours: windowHours, in: series) }
    }
}
