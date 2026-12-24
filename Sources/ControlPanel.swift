import ServiceManagement
import SwiftUI

/// Whether the popover is showing, so the scene inside only runs when somebody can see it.
final class PanelState: ObservableObject {
    @Published var open = false
    @Published var settings = false
}

/// The menu bar popover. The scene is the control: the kite sets wind and amount, the friends come and go
/// when you click them, and shaking a snow globe brings its season. Everything that needs a number lives in Settings.
struct ControlPanel: View {
    @ObservedObject var s = SnowSettings.shared
    @ObservedObject var state: PanelState
    let stage: StageScene
    let onQuit: () -> Void

    static let size = StageScene.full

    private var palette: SeasonLandscape.Palette { SeasonLandscape.palette(s.season) }
    private func color(_ hex: UInt32) -> Color { Color(nsColor: Toy.color(hex)) }

    var body: some View {
        ZStack(alignment: .top) {
            color(palette.base)
            home
                .opacity(state.settings ? 0 : 1)
                .offset(x: state.settings ? -40 : 0)
                .allowsHitTesting(!state.settings)
                .accessibilityHidden(state.settings)
            if state.settings {
                SettingsPage(accent: color(palette.accent), onQuit: onQuit) { withAnimation(.smooth(duration: 0.3)) { state.settings = false } }
                    .transition(.offset(x: 60).combined(with: .opacity))
            }
        }
        .frame(width: ControlPanel.size.width, height: ControlPanel.size.height)
        .environment(\.colorScheme, .dark)
        .tint(color(palette.accent))
        .animation(.smooth(duration: 0.6), value: s.season)
    }

    // MARK: - Home

    private var home: some View {
        ZStack(alignment: .topLeading) {
            StageView(scene: stage, running: state.open && !state.settings)
            heading
            names.offset(y: SeasonLandscape.size.height - 28)
            seasons.offset(y: StageScene.full.height - StageScene.shelfTop + 7)
            footer.frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(width: StageScene.full.width, height: StageScene.full.height)
    }

    private var heading: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                Text(s.season.title).font(.gummy(36, 700))
                    .contentTransition(.opacity)
                Text(s.paused ? "Paused" : (s.kiteUsed ? s.conditions : "Drag the kite to change the weather"))
                    .font(.gummy(15, 500))
                    .foregroundStyle(.white.opacity(0.95))
            }
            .shadow(color: .black.opacity(0.35), radius: 5, y: 1)
            .fixedSize()
            .frame(width: s.season == .rain ? 84 : nil, alignment: .leading)
            .allowsHitTesting(false)
            Spacer(minLength: 0)
            if s.season == .rain { RainfallPicker(value: $s.rainfall).transition(.opacity) }
            RoundButton(symbol: s.paused ? "play.fill" : "pause.fill", label: s.paused ? "Resume weather" : "Pause weather") { s.paused.toggle() }
        }
        .foregroundStyle(.white)
        .padding(.leading, 20).padding(.trailing, 14).padding(.top, 14)
    }

    private var names: some View {
        HStack(spacing: 0) {
            ForEach(Kind.allCases, id: \.self) { k in
                let out = s.friendsOn && s.shows(k)
                Button { stage.toggle(k) } label: {
                    Text(k.title).font(.gummy(14, 600)).foregroundStyle(.white.opacity(out ? 1 : 0.65))
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                        .frame(width: 69.6, height: 22)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(k.title)
                .accessibilityValue(out ? "On the desktop" : "Asleep")
                .help(out ? "Send \(k.title) to sleep" : "Wake \(k.title)")
            }
        }
        .padding(.horizontal, 12)
    }

    /// Names carved into the front of the shelf, under each globe.
    private var seasons: some View {
        HStack(spacing: 0) {
            ForEach(Season.allCases, id: \.self) { season in
                let on = season == s.season
                Button { stage.pick(season) } label: {
                    Text(season.title).font(.gummy(13.5, on ? 700 : 500))
                        .foregroundStyle(on ? Color(red: 1, green: 0.93, blue: 0.78) : Color(red: 1, green: 0.88, blue: 0.76).opacity(0.78))
                        .shadow(color: .black.opacity(0.45), radius: 0.5, y: 1)
                        .frame(width: 69.6, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 12)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            RoundButton(symbol: s.sound ? "speaker.wave.2.fill" : "speaker.slash.fill", label: s.sound ? "Mute" : "Unmute", quiet: true) { s.sound.toggle() }
            SoftSlider(title: "Volume", value: $s.volume, range: 0...1).frame(width: 96)
                .disabled(!s.sound).opacity(s.sound ? 1 : 0.4)
            Spacer()
            if s.season.collects {
                Button(s.season.clearTitle) { s.sweep.send() }
                    .buttonStyle(PillButton())
            }
            RoundButton(symbol: "slider.horizontal.3", label: "Settings", quiet: true) {
                withAnimation(.smooth(duration: 0.3)) { state.settings = true }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
    }
}

// MARK: - Pieces

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

private struct RoundButton: View {
    let symbol: String
    let label: String
    var quiet = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.white.opacity(hover ? 1 : 0.88))
                .frame(width: 32, height: 32)
                .background(quiet ? Color.white.opacity(hover ? 0.14 : 0.08) : Color.black.opacity(hover ? 0.34 : 0.24), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A soft track with a round bead, filled from the middle when the value can go both ways.
private struct SoftSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    @State private var held = false

    var body: some View {
        GeometryReader { g in
            let w = g.size.width - 16, u = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
            let zero: CGFloat = range.lowerBound < 0 ? 0.5 : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16)).frame(height: 7)
                Capsule().fill(.tint).frame(width: max(7, abs(u - zero) * w + (zero == 0 ? 8 : 0)), height: 7)
                    .offset(x: zero == 0 ? 0 : 8 + min(u, zero) * w)
                Circle().fill(.white).frame(width: 16, height: 16).scaleEffect(held ? 1.18 : 1)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .offset(x: u * w)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                held = true
                var v = Double(max(0, min(1, (d.location.x - 8) / w))) * (range.upperBound - range.lowerBound) + range.lowerBound
                if range.lowerBound < 0, abs(v) < 0.05 { v = 0 }
                value = v
            }.onEnded { _ in held = false })
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: held)
        }
        .frame(height: 20)
        .accessibilityRepresentation { Slider(value: $value, in: range) { Text(title) } }
    }
}

private struct SoftToggle: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { c.isOn.toggle() } label: {
            HStack {
                c.label
                Capsule().fill(c.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.white.opacity(0.18))).frame(width: 36, height: 21)
                    .overlay(alignment: c.isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 16, height: 16).padding(2.5).shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: c.isOn)
        .accessibilityRepresentation { Toggle(isOn: c.$isOn) { c.label } }
    }
}

/// How hard it rains, from a drizzle to a thunderstorm.
private struct RainfallPicker: View {
    @Binding var value: SnowSettings.Rainfall
    @Namespace private var mark

    var body: some View {
        HStack(spacing: 0) {
            ForEach(SnowSettings.Rainfall.allCases, id: \.self) { level in
                let on = level == value
                Button { value = level } label: {
                    Text(level.rawValue).font(.gummy(14, on ? 700 : 500)).foregroundStyle(.white.opacity(on ? 1 : 0.82))
                        .padding(.horizontal, 11).frame(height: 26)
                        .background { if on { Capsule().fill(.white.opacity(0.2)).matchedGeometryEffect(id: "level", in: mark) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.black.opacity(0.24), in: Capsule())
        .animation(.spring(response: 0.32, dampingFraction: 0.8), value: value)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Rainfall")
    }
}

private struct PillButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.gummy(14, 600))
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(.white.opacity(configuration.isPressed ? 0.18 : 0.08), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - Settings

private struct SettingsPage: View {
    @ObservedObject var s = SnowSettings.shared
    let accent: Color
    let onQuit: () -> Void
    let onBack: () -> Void
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var axOK = AX.trusted

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                RoundButton(symbol: "chevron.left", label: "Back", quiet: true, action: onBack)
                Text("Settings").font(.gummy(26, 700))
                Spacer()
            }
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    section(s.season.title) {
                        if s.season == .winter { presets }
                        if s.season == .rain {
                            RainfallPicker(value: $s.rainfall)
                            if s.storm { toggle("Lightning flashes", $s.lightning) }
                        }
                        slider("Amount", $s.amount, 0...1)
                        slider("Wind", $s.wind, -1...1)
                        slider("Size", $s.flakeSize, 0.6...1.8)
                        slider(s.season == .summer ? "Drift" : "Fall speed", $s.fallSpeed, 0.4...1.8)
                        if s.season.collects {
                            toggle(s.season.collectionTitle, $s.accumulate)
                            slider("Build-up", $s.buildUp, 0...1).disabled(!s.accumulate).opacity(s.accumulate ? 1 : 0.45)
                            toggle("Gather on the Dock too", $s.dockSnow)
                        }
                    }
                    section("Friends") {
                        toggle("Friends on the desktop", $s.friendsOn)
                        slider("Size", $s.friendSize, 0.7...1.8).disabled(!s.friendsOn).opacity(s.friendsOn ? 1 : 0.45)
                        if s.season == .winter { toggle("Snowball fights", $s.fights) }
                    }
                    if s.season == .winter {
                        section("Frost") {
                            toggle("Desktop icons freeze over", $s.frost)
                            toggle("Dock freezes over", $s.frostDock)
                            if !axOK && (s.frost || s.frostDock) { permission }
                        }
                    }
                    section("Sound") {
                        toggle(s.season == .rain ? "Rain and thunder" : "Soft wind", $s.sound)
                        toggle("Crackling fire", $s.fireplace).disabled(!s.sound).opacity(s.sound ? 1 : 0.45)
                    }
                    section("General") {
                        toggle("Weather follows the pointer", $s.cursorBreeze)
                        toggle("Open at login", loginBinding)
                    }
                    Button("Quit Hushfall", action: onQuit).buttonStyle(PillButton())
                }
                .padding(.horizontal, 20).padding(.bottom, 20).padding(.top, 4)
            }
        }
        .foregroundStyle(.white)
        .onAppear { axOK = AX.trusted }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title).font(.gummy(17, 700)).foregroundStyle(accent)
            content()
        }
    }

    private func slider(_ title: String, _ v: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.gummy(14.5)).frame(width: 84, alignment: .leading)
            SoftSlider(title: title, value: v, range: range)
        }
    }

    private func toggle(_ title: String, _ v: Binding<Bool>) -> some View {
        Toggle(isOn: v) { Text(title).font(.gummy(14.5)).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(SoftToggle())
    }

    private var presets: some View {
        HStack(spacing: 6) {
            ForEach(Preset.allCases) { p in
                Button(p.rawValue) { withAnimation(.smooth) { s.apply(p) } }.buttonStyle(PillButton())
            }
        }
        .lineLimit(1).fixedSize()
    }

    /// Icons can only freeze once Hushfall may see where they are.
    private var permission: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("To frost your icons, Hushfall needs Accessibility access. It only reads where they are.")
                .font(.gummy(13.5)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            Button("Allow") {
                AX.ask()
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                for t in [2.0, 5, 10, 20] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { axOK = AX.trusted } }
            }
            .buttonStyle(PillButton())
        }
    }

    private var loginBinding: Binding<Bool> {
        Binding(get: { atLogin }, set: { on in
            do {
                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch { NSApp.presentError(error) }
            atLogin = SMAppService.mainApp.status == .enabled
        })
    }
}
