import Combine
import Foundation

enum Preset: String, CaseIterable, Identifiable {
    case firstSnow = "First Snow", quietNight = "Quiet Night", cozy = "Cozy", blizzard = "Blizzard"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .firstSnow: return "sparkles"
        case .quietNight: return "moon.stars"
        case .cozy: return "cup.and.saucer"
        case .blizzard: return "wind.snow"
        }
    }
}

final class SnowSettings: ObservableObject {
    static let shared = SnowSettings()
    private static let d = UserDefaults.standard

    @Published var paused: Bool { didSet { save("paused", paused) } }
    @Published var amount: Double { didSet { save("amount", amount) } }
    @Published var flakeSize: Double { didSet { save("flakeSize", flakeSize) } }
    @Published var fallSpeed: Double { didSet { save("fallSpeed", fallSpeed) } }
    @Published var wind: Double { didSet { save("wind", wind) } }
    @Published var accumulate: Bool { didSet { save("accumulate", accumulate) } }
    @Published var buildUp: Double { didSet { save("buildUp", buildUp) } }
    @Published var cursorBreeze: Bool { didSet { save("cursorBreeze", cursorBreeze) } }
    @Published var friendsOn: Bool { didSet { save("friendsOn", friendsOn) } }
    @Published var showButton: Bool { didSet { save("showButton", showButton) } }
    @Published var showPebble: Bool { didSet { save("showPebble", showPebble) } }
    @Published var showPuff: Bool { didSet { save("showPuff", showPuff) } }
    @Published var friendSize: Double { didSet { save("friendSize", friendSize) } }
    @Published var fireplace: Bool { didSet { save("fireplace", fireplace) } }
    @Published var frost: Bool { didSet { save("frost", frost) } }          // desktop icons freeze over
    @Published var frostDock: Bool { didSet { save("frostDock", frostDock) } } // the Dock pill freezes over
    @Published var dockSnow: Bool { didSet { save("dockSnow", dockSnow) } }   // snow piles on top of the Dock
    @Published var fights: Bool { didSet { save("fights", fights) } }
    @Published var sound: Bool { didSet { save("sound", sound) } }
    @Published var volume: Double { didSet { save("volume", volume) } }

    /// Fired by "Sweep it all away".
    let sweep = PassthroughSubject<Void, Never>()

    private init() {
        func dbl(_ k: String, _ v: Double) -> Double { SnowSettings.d.object(forKey: k) as? Double ?? v }
        func flag(_ k: String, _ v: Bool) -> Bool { SnowSettings.d.object(forKey: k) as? Bool ?? v }
        paused = flag("paused", false)
        amount = dbl("amount", 0.45)
        flakeSize = dbl("flakeSize", 1.0)
        fallSpeed = dbl("fallSpeed", 1.0)
        wind = dbl("wind", 0.12)
        accumulate = flag("accumulate", true)
        buildUp = dbl("buildUp", 0.5)
        cursorBreeze = flag("cursorBreeze", true)
        friendsOn = flag("friendsOn", true)
        showButton = flag("showButton", true)
        showPebble = flag("showPebble", true)
        showPuff = flag("showPuff", true)
        var fs = dbl("friendSize", 1.4)
        if SnowSettings.d.object(forKey: "v12") == nil {
            SnowSettings.d.set(true, forKey: "v12")
            fs = max(fs, 1.4)
        }
        friendSize = fs
        fights = flag("fights", true)
        frost = flag("frost", true)
        frostDock = flag("frostDock", true)
        dockSnow = flag("dockSnow", true)
        fireplace = flag("fireplace", true)
        sound = flag("sound", true)
        volume = dbl("volume", 0.3)
    }

    private func save(_ k: String, _ v: Any) { SnowSettings.d.set(v, forKey: k) }

    func shows(_ k: Kind) -> Bool {
        switch k {
        case .button: return showButton
        case .pebble: return showPebble
        case .puff: return showPuff
        }
    }

    func toggle(_ k: Kind) {
        switch k {
        case .button: showButton.toggle()
        case .pebble: showPebble.toggle()
        case .puff: showPuff.toggle()
        }
    }

    func apply(_ p: Preset) {
        paused = false
        switch p {
        case .firstSnow: amount = 0.22; flakeSize = 1.2; fallSpeed = 0.7; wind = 0.04; buildUp = 0.3
        case .quietNight: amount = 0.38; flakeSize = 0.95; fallSpeed = 0.55; wind = -0.08; buildUp = 0.45
        case .cozy: amount = 0.55; flakeSize = 1.1; fallSpeed = 0.85; wind = 0.15; buildUp = 0.6
        case .blizzard: amount = 1.0; flakeSize = 0.9; fallSpeed = 1.7; wind = 0.85; buildUp = 0.9
        }
    }
}
