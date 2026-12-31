import Foundation

/// 离线城市中心坐标，摘自 Natural Earth 1:10m Populated Places（公有领域）。
/// https://www.naturalearthdata.com/downloads/10m-cultural-vectors/10m-populated-places/
struct SunCity: Equatable {
    let name: String
    var localizedName: String { L("city." + name) }
    let point: SunPoint
    let zoneID: String
    var zone: TimeZone { TimeZone(identifier: zoneID) ?? .current }

    private init(_ name: String, _ lat: Double, _ lon: Double, _ zoneID: String = "Asia/Shanghai") {
        self.name = name
        self.point = SunPoint(lat, lon)
        self.zoneID = zoneID
    }

    static func named(_ name: String) -> SunCity? {
        regions.lazy.flatMap(\.cities).first { $0.name == name }
    }

    struct Region {
        let name: String
        var localizedName: String { L("region." + name) }
        let cities: [SunCity]
    }

    static let regions = [
        Region(name: "华北及东北", cities: [
            SunCity("北京", 39.9, 116.4),
            SunCity("天津", 39.1, 117.2),
            SunCity("石家庄", 38.1, 114.5),
            SunCity("太原", 37.9, 112.5),
            SunCity("呼和浩特", 40.8, 111.7),
            SunCity("沈阳", 41.8, 123.4),
            SunCity("大连", 38.9, 121.6),
            SunCity("长春", 43.9, 125.3),
            SunCity("哈尔滨", 45.8, 126.6),
        ]),
        Region(name: "华东", cities: [
            SunCity("上海", 31.2, 121.4),
            SunCity("南京", 32.1, 118.8),
            SunCity("苏州", 31.3, 120.6),
            SunCity("无锡", 31.6, 120.3),
            SunCity("杭州", 30.3, 120.2),
            SunCity("宁波", 29.9, 121.5),
            SunCity("温州", 28.0, 120.6),
            SunCity("合肥", 31.9, 117.3),
            SunCity("福州", 26.1, 119.3),
            SunCity("厦门", 24.5, 118.1),
            SunCity("南昌", 28.7, 115.9),
            SunCity("济南", 36.7, 117.0),
            SunCity("青岛", 36.1, 120.3),
        ]),
        Region(name: "华中及华南", cities: [
            SunCity("郑州", 34.8, 113.7),
            SunCity("武汉", 30.6, 114.3),
            SunCity("长沙", 28.2, 113.0),
            SunCity("广州", 23.1, 113.3),
            SunCity("深圳", 22.6, 114.1),
            SunCity("佛山", 23.0, 113.1),
            SunCity("珠海", 22.3, 113.6),
            SunCity("东莞", 23.1, 113.7),
            SunCity("南宁", 22.8, 108.3),
            SunCity("海口", 20.1, 110.3),
            SunCity("三亚", 18.3, 109.5),
        ]),
        Region(name: "西南及西北", cities: [
            SunCity("重庆", 29.6, 106.6),
            SunCity("成都", 30.7, 104.1),
            SunCity("贵阳", 26.6, 106.7),
            SunCity("昆明", 25.1, 102.7),
            SunCity("拉萨", 29.6, 91.1),
            SunCity("西安", 34.3, 108.9),
            SunCity("兰州", 36.1, 103.8),
            SunCity("西宁", 36.6, 101.8),
            SunCity("银川", 38.5, 106.3),
            SunCity("乌鲁木齐", 43.8, 87.6),
        ]),
        Region(name: "港澳台", cities: [
            SunCity("香港", 22.3, 114.2, "Asia/Hong_Kong"),
            SunCity("澳门", 22.2, 113.5, "Asia/Macau"),
            SunCity("台北", 25.0, 121.6, "Asia/Taipei"),
            SunCity("高雄", 22.6, 120.3, "Asia/Taipei"),
        ]),
        Region(name: "亚洲其他城市", cities: [
            SunCity("东京", 35.7, 139.7, "Asia/Tokyo"),
            SunCity("大阪", 34.8, 135.5, "Asia/Tokyo"),
            SunCity("首尔", 37.6, 127.0, "Asia/Seoul"),
            SunCity("新加坡", 1.3, 103.9, "Asia/Singapore"),
            SunCity("曼谷", 13.8, 100.5, "Asia/Bangkok"),
            SunCity("吉隆坡", 3.2, 101.7, "Asia/Kuala_Lumpur"),
            SunCity("雅加达", -6.2, 106.8, "Asia/Jakarta"),
            SunCity("马尼拉", 14.6, 121.0, "Asia/Manila"),
            SunCity("新德里", 28.6, 77.2, "Asia/Kolkata"),
            SunCity("孟买", 19.0, 72.9, "Asia/Kolkata"),
            SunCity("迪拜", 25.2, 55.3, "Asia/Dubai"),
        ]),
        Region(name: "欧洲及非洲", cities: [
            SunCity("伦敦", 51.5, -0.1, "Europe/London"),
            SunCity("巴黎", 48.9, 2.3, "Europe/Paris"),
            SunCity("柏林", 52.5, 13.4, "Europe/Berlin"),
            SunCity("罗马", 41.9, 12.5, "Europe/Rome"),
            SunCity("马德里", 40.4, -3.7, "Europe/Madrid"),
            SunCity("阿姆斯特丹", 52.4, 4.9, "Europe/Amsterdam"),
            SunCity("苏黎世", 47.4, 8.5, "Europe/Zurich"),
            SunCity("斯德哥尔摩", 59.4, 18.1, "Europe/Stockholm"),
            SunCity("莫斯科", 55.8, 37.6, "Europe/Moscow"),
            SunCity("伊斯坦布尔", 41.1, 29.0, "Europe/Istanbul"),
            SunCity("开罗", 30.1, 31.2, "Africa/Cairo"),
            SunCity("开普敦", -33.9, 18.4, "Africa/Johannesburg"),
        ]),
        Region(name: "美洲", cities: [
            SunCity("纽约", 40.8, -74.0, "America/New_York"),
            SunCity("波士顿", 42.3, -71.1, "America/New_York"),
            SunCity("芝加哥", 41.8, -87.8, "America/Chicago"),
            SunCity("西雅图", 47.6, -122.3, "America/Los_Angeles"),
            SunCity("旧金山", 37.8, -122.4, "America/Los_Angeles"),
            SunCity("洛杉矶", 34.0, -118.2, "America/Los_Angeles"),
            SunCity("温哥华", 49.3, -123.1, "America/Vancouver"),
            SunCity("多伦多", 43.7, -79.4, "America/Toronto"),
            SunCity("蒙特利尔", 45.5, -73.6, "America/Toronto"),
            SunCity("墨西哥城", 19.4, -99.1, "America/Mexico_City"),
            SunCity("圣保罗", -23.6, -46.6, "America/Sao_Paulo"),
            SunCity("布宜诺斯艾利斯", -34.6, -58.4, "America/Argentina/Buenos_Aires"),
        ]),
        Region(name: "大洋洲", cities: [
            SunCity("悉尼", -33.9, 151.2, "Australia/Sydney"),
            SunCity("墨尔本", -37.8, 145.0, "Australia/Melbourne"),
            SunCity("布里斯班", -27.5, 153.0, "Australia/Brisbane"),
            SunCity("珀斯", -32.0, 115.8, "Australia/Perth"),
            SunCity("奥克兰", -36.8, 174.8, "Pacific/Auckland"),
            SunCity("惠灵顿", -41.3, 174.8, "Pacific/Auckland"),
        ]),
    ]
}
