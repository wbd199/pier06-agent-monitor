import Foundation

/// 坐标只需城市级精度。定位结果进入内存缓存和偏好前都取整到 0.1°。
struct SunPoint: Codable, Equatable {
    let latitude: Double
    let longitude: Double

    init(_ lat: Double, _ lon: Double) {
        latitude = (lat * 10).rounded() / 10
        longitude = (lon * 10).rounded() / 10
    }

    var valid: Bool { (-90...90).contains(latitude) && (-180...180).contains(longitude) }
}

/// 用绝对时刻表示日出和日落。系统时区、手选城市的时区和夏令时不改变挂钟读数。
struct SolarDay: Equatable {
    let sunrise: Date
    let sunset: Date

    // 太阳位置用 USNO 的近似式，日出日落的天顶角和时角采用 NOAA 的约定。
    // https://aa.usno.navy.mil/faq/sun_approx
    // https://gml.noaa.gov/grad/solcalc/solareqns.PDF
    init?(on date: Date, at point: SunPoint, zone: TimeZone) {
        guard point.valid else { return nil }
        let rad = Double.pi / 180
        let latitude = point.latitude * rad
        let offset = Double(zone.secondsFromGMT(for: date))
        let day = floor((date.timeIntervalSince1970 + offset) / 86400)
        // 经度与民用时区可能分处国际日期变更线两侧，取最接近当地正午的太阳正午。
        let shift = ((point.longitude * 240 - offset) / 86400).rounded()
        let noon = (day + shift + 0.5) * 86400 - point.longitude * 240

        func event(_ sign: Double) -> Date? {
            var time = noon
            // 先用正午的赤纬估算，再以事件发生时的赤纬修正。
            for _ in 0..<2 {
                let days = time / 86400 - 10957.5  // J2000.0
                let anomaly = (357.529 + 0.98560028 * days) * rad
                let mean = (280.459 + 0.98564736 * days) * rad
                let longitude = mean + (1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * rad
                let tilt = (23.439 - 0.00000036 * days) * rad
                let declination = asin(sin(tilt) * sin(longitude))
                let rightAscension = atan2(cos(tilt) * sin(longitude), cos(longitude))
                let equation = (mean - rightAscension).remainder(dividingBy: 2 * .pi)
                let cosine = (cos(90.833 * rad) - sin(latitude) * sin(declination))
                    / (cos(latitude) * cos(declination))
                guard (-1...1).contains(cosine) else { return nil }
                time = noon + (sign * acos(cosine) - equation) / rad * 240
            }
            return Date(timeIntervalSince1970: (time / 60).rounded() * 60)
        }

        guard let rise = event(-1), let set = event(1),
              set > rise, set.timeIntervalSince(rise) < 86400 else { return nil }
        sunrise = rise
        sunset = set
    }

    func label(in zone: TimeZone) -> String {
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = zone
        func time(_ date: Date) -> String {
            let c = clock.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        }
        return L("light.sun", time(sunrise), time(sunset))
    }

    func phase(at date: Date) -> (value: Double, morning: Bool) {
        let daylight = sunset.timeIntervalSince(sunrise) / 60
        let elapsed = floor(date.timeIntervalSince1970 / 60) - sunrise.timeIntervalSince1970 / 60
        // 日出前后 45 分钟、日落前后 60 分钟。高纬的短昼或短夜按比例压缩，避免交叠。
        let factor = min(1, daylight / 105, (1440 - daylight) / 105)
        let dawn = 45 * factor, dusk = 60 * factor
        let minute = elapsed - floor((elapsed + dawn) / 1440) * 1440
        if minute < dawn { return (1 - minute / dawn, true) }
        return (1 + (minute - daylight) / dusk, false)
    }
}
