import AppKit
import CoreLocation

/// 用单次请求取代持续定位。预览、窗口自检和测试不实例化系统定位器。
protocol SunLocating: AnyObject {
    var authorization: CLAuthorizationStatus { get }
    var permissionChanged: (() -> Void)? { get set }
    @MainActor func askPermission()
    func request(_ reply: @escaping (CLLocation?) -> Void)
    func cancel()
}

final class SunLocation: NSObject, SunLocating, CLLocationManagerDelegate {
    private var manager = CLLocationManager()
    private var completion: ((CLLocation?) -> Void)?
    var permissionChanged: (() -> Void)?
    var authorization: CLAuthorizationStatus { manager.authorizationStatus }

    override init() {
        super.init()
        configure()
    }

    private func configure() {
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        manager.delegate = self
    }

    @MainActor func askPermission() {
        guard authorization == .notDetermined else { return }
        // 设置窗口属于非激活式菜单栏应用。只有用户亲自开启此功能才申请授权。
        NSApp.activate()
        manager.requestWhenInUseAuthorization()
    }

    func request(_ reply: @escaping (CLLocation?) -> Void) {
        completion = reply
        manager.requestLocation()
    }

    func cancel() {
        guard completion != nil else { return }
        completion = nil
        // 跨时区时可能立即发起新请求，隔离旧请求在队列里的延迟回调。
        manager.delegate = nil
        manager.stopUpdatingLocation()
        manager = CLLocationManager()
        configure()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager === self.manager else { return }
        permissionChanged?()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard manager === self.manager else { return }
        finish(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard manager === self.manager else { return }
        finish(nil)
    }

    private func finish(_ location: CLLocation?) {
        let reply = completion
        completion = nil
        reply?(location)
    }
}
