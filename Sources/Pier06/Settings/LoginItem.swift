import Combine
import ServiceManagement

protocol LoginService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginService {}

/// 登录项由 macOS 管理，不另存一份可能过期的偏好。
@MainActor final class LoginItem: ObservableObject {
    private let service: LoginService?
    @Published private(set) var status: SMAppService.Status = .notRegistered
    @Published private(set) var failure: String?

    init(service: LoginService?) {
        self.service = service
    }

    func refresh() {
        guard let service else { return }
        let current = service.status
        if status != current {
            status = current
            failure = nil
        }
    }

    func setEnabled(_ enabled: Bool) {
        guard let service else { return }
        refresh()
        guard status != .requiresApproval, enabled != (status == .enabled) else { return }
        failure = nil
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            failure = error.localizedDescription
        }
        refresh()
    }
}
