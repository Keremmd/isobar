import CoreMotion
import Observation

/// Live barometer readings from the iPhone's altimeter, shown as hPa.
@MainActor @Observable
final class SensorService {
    private(set) var hPa: Double?
    let isAvailable: Bool

    @ObservationIgnored private let altimeter = CMAltimeter()
    @ObservationIgnored private var isRunning = false

    init(isAvailable: Bool = CMAltimeter.isRelativeAltitudeAvailable()) {
        self.isAvailable = isAvailable
    }

    /// CoreMotion reports kilopascals; 1 kPa = 10 hPa.
    nonisolated static func hPa(fromKPa kPa: Double) -> Double { kPa * 10 }

    func start() {
        guard isAvailable, !isRunning else { return }
        isRunning = true
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
            guard let kPa = data?.pressure.doubleValue else { return }
            MainActor.assumeIsolated { self?.hPa = Self.hPa(fromKPa: kPa) }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        altimeter.stopRelativeAltitudeUpdates()
    }
}
