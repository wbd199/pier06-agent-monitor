import Foundation

/// The installed studio uses macOS defaults. Offline checks and tests never open a defaults domain.
public protocol PreferenceStore: AnyObject {
    func register(defaults: [String: Any])
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
    func object(forKey key: String) -> Any?
    func bool(forKey key: String) -> Bool
    func integer(forKey key: String) -> Int
    func string(forKey key: String) -> String?
    func stringArray(forKey key: String) -> [String]?
    func dictionary(forKey key: String) -> [String: Any]?
    func data(forKey key: String) -> Data?
}

extension UserDefaults: PreferenceStore {}

package final class MemoryPreferences: PreferenceStore {
    private var registered = [String: Any]()
    private var values = [String: Any]()

    package init() {}
    package func register(defaults: [String: Any]) { registered.merge(defaults) { _, new in new } }
    package func set(_ value: Any?, forKey key: String) { values[key] = value }
    package func removeObject(forKey key: String) { values.removeValue(forKey: key) }
    package func object(forKey key: String) -> Any? { values[key] ?? registered[key] }
    package func bool(forKey key: String) -> Bool { object(forKey: key) as? Bool ?? false }
    package func integer(forKey key: String) -> Int { object(forKey: key) as? Int ?? 0 }
    package func string(forKey key: String) -> String? { object(forKey: key) as? String }
    package func stringArray(forKey key: String) -> [String]? { object(forKey: key) as? [String] }
    package func dictionary(forKey key: String) -> [String: Any]? { object(forKey: key) as? [String: Any] }
    package func data(forKey key: String) -> Data? { object(forKey: key) as? Data }
}
