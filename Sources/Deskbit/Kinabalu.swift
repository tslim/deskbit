import Foundation

enum Landscape: String, Codable, Sendable {
    case kundasang = "Kundasang"
    case tanjungAru = "TanjungAru"

    static func saved(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: "landscape").flatMap(Self.init(rawValue:)) ?? .kundasang
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: "landscape")
    }
}

struct Scenery: Equatable, Sendable {
    let landscape: Landscape
    let phase: Kinabalu

    var assetName: String { "\(landscape.rawValue)-\(phase)" }
}

// Keep the original raw values for saved time-of-day settings and older widget snapshots.
enum Kinabalu: String, Codable, Sendable {
    case sunrise = "Kinabalu-sunrise"
    case day = "Kinabalu-day"
    case sunset = "Kinabalu"
    case night = "Kinabalu-night"

    static var savedBackground: Kinabalu? {
        get { UserDefaults.standard.string(forKey: "background").flatMap(Kinabalu.init(rawValue:)) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: "background") }
    }

    // Approximate solar coordinates at the midpoint of the displayed minute, relative to J2000.
    static func at(_ time: Date) -> Self {
        let radians = Double.pi / 180
        let latitude = 5.9804 * radians
        let longitude = 116.0735
        let minute = floor(time.timeIntervalSince1970 / 60)
        let days = (minute + 0.5) / 1440 - 10957.5
        let anomaly = (357.529 + 0.98560028 * days) * radians
        let ecliptic = (280.459 + 0.98564736 * days + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * radians
        let tilt = (23.439 - 0.00000036 * days) * radians
        let rightAscension = atan2(cos(tilt) * sin(ecliptic), cos(ecliptic))
        let declination = asin(sin(tilt) * sin(ecliptic))
        let hourAngle = (280.46061837 + 360.98564736629 * days + longitude) * radians - rightAscension
        let altitude = asin(sin(latitude) * sin(declination)
                            + cos(latitude) * cos(declination) * cos(hourAngle)) / radians

        if altitude < -6 { return .night }
        if altitude >= 6 { return .day }
        return sin(hourAngle) < 0 ? .sunrise : .sunset
    }
}
