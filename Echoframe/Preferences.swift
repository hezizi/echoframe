import Foundation

/// 用户设置。「演示模式」默认打开：录鼠标指针并标出点击。
final class Preferences {
    private static let demoModeKey = "demoMode"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [Self.demoModeKey: true])
    }

    var demoMode: Bool {
        get { defaults.bool(forKey: Self.demoModeKey) }
        set { defaults.set(newValue, forKey: Self.demoModeKey) }
    }
}
