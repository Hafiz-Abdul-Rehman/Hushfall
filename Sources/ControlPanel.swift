import ServiceManagement
import SwiftUI

private let ice = Color(red: 0.42, green: 0.64, blue: 1.0)

private enum Tab: String, CaseIterable, Identifiable {
    case snow = "Snow", friends = "Friends", frost = "Frost", ambience = "Sound"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .snow: return "snowflake"
        case .friends: return "heart.fill"
        case .frost: return "snowflake.circle"
        case .ambience: return "sparkles"
        }
    }
}

/// The menu bar panel. Kept short (tabs instead of one long column) so it always fits under the menu bar.
struct ControlPanel: View {
    @ObservedObject var s = SnowSettings.shared
    let hero: NSImage
    let portraits: [Kind: NSImage]
    let onQuit: () -> Void
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var tab: Tab = .snow
    @State private var axOK = AX.trusted

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if (s.frost || s.frostDock) && !axOK { frostBanner }
            presets
            tabs
            Group {
                switch tab {
                case .snow: snowTab
                case .friends: friendsTab
                case .frost: frostTab
                case .ambience: ambienceTab
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 272, maxHeight: 272, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.045)))
            HStack {
                Text("Hushfall 1.2").font(.system(size: 10.5, design: .rounded)).foregroundStyle(.tertiary)
                Spacer()
                Button("Quit", action: onQuit).buttonStyle(.borderless).font(.system(size: 12))
            }
        }
        .padding(14)
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
        .tint(ice)
        .onAppear { axOK = AX.trusted }
    }

    // MARK: - Tabs

    private var snowTab: some View {
        VStack(alignment: .leading, spacing: 9) {
            slider("Amount", "cloud.snow", $s.amount, 0...1)
            slider("Flake size", "circle.hexagongrid", $s.flakeSize, 0.6...1.8)
            slider("Fall speed", "arrow.down.circle", $s.fallSpeed, 0.4...1.8)
            windRow
            Divider().opacity(0.5)
            toggle("Snow piles up on windows", $s.accumulate)
            HStack(spacing: 8) {
                slider("Build-up", "square.stack.3d.up", $s.buildUp, 0...1)
                    .disabled(!s.accumulate).opacity(s.accumulate ? 1 : 0.45)
                Button { s.sweep.send() } label: { Image(systemName: "wind") }
                    .buttonStyle(.bordered).controlSize(.small)
                    .help("Sweep all the snow away")
            }
        }
    }

    private var friendsTab: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                ForEach(Kind.allCases, id: \.self) { k in friend(k) }
            }
            .disabled(!s.friendsOn).opacity(s.friendsOn ? 1 : 0.45)
            toggle("Friends on the desktop", $s.friendsOn)
            toggle("Snowball fights", $s.fights)
            slider("Size", "arrow.up.left.and.arrow.down.right", $s.friendSize, 0.7...1.8)
            Text("Click a friend to throw a snowball. They throw back!")
                .font(.system(size: 10.5)).foregroundStyle(.secondary)
        }
    }

    private var frostTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            toggle("Desktop icons freeze over", $s.frost)
            toggle("Dock freezes over", $s.frostDock)
            toggle("Snow piles on the Dock", $s.dockSnow)
            Text("Frost forms slowly. Point at an icon or the Dock and it melts, then freezes again after a while.")
                .font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !axOK {
                Text("Needs Accessibility access to find your icons.")
                    .font(.system(size: 10.5)).foregroundStyle(.orange)
            }
        }
    }

    private var ambienceTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            toggle("Cursor makes a breeze", $s.cursorBreeze)
            toggle("Soft wind sound", $s.sound)
            slider("Volume", "speaker.wave.2", $s.volume, 0...1).disabled(!s.sound).opacity(s.sound ? 1 : 0.45)
            toggle("Crackling fireplace", $s.fireplace).disabled(!s.sound).opacity(s.sound ? 1 : 0.45)
            Divider().opacity(0.5)
            Toggle("Open at login", isOn: Binding(get: { atLogin }, set: { on in
                do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
                atLogin = SMAppService.mainApp.status == .enabled
            }))
            .toggleStyle(.switch).controlSize(.mini).font(.system(size: 12))
        }
    }

    // MARK: - Pieces

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(red: 0.36, green: 0.5, blue: 0.86), Color(red: 0.15, green: 0.2, blue: 0.42)],
                                             startPoint: .top, endPoint: .bottom))
                Image(nsImage: hero).resizable().scaledToFit().padding(3)
            }
            .frame(width: 48, height: 48)
            .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Hushfall").font(.system(size: 20, weight: .bold, design: .rounded))
                Text(s.paused ? "Snow is resting" : "Snow, softly falling")
                    .font(.system(size: 12, design: .rounded)).foregroundStyle(.secondary)
            }
            Spacer()
            Button { s.paused.toggle() } label: {
                Image(systemName: s.paused ? "play.fill" : "pause.fill")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(ice.opacity(0.18)))
                    .foregroundStyle(ice)
            }
            .buttonStyle(.plain)
            .help(s.paused ? "Let it snow" : "Pause the snow")
        }
    }

    /// Icons can only freeze once Hushfall may see where they are.
    private var frostBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "snowflake.circle.fill").font(.system(size: 22)).foregroundStyle(ice)
            VStack(alignment: .leading, spacing: 1) {
                Text("Let your icons freeze").font(.system(size: 12, weight: .semibold, design: .rounded))
                Text("Allow Accessibility so Hushfall can find them.").font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Allow…") {
                AX.ask()
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                for t in [2.0, 5, 10, 20] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { axOK = AX.trusted } }
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(ice.opacity(0.14)))
    }

    private var presets: some View {
        HStack(spacing: 6) {
            ForEach(Preset.allCases) { p in
                Button { withAnimation { s.apply(p) } } label: {
                    VStack(spacing: 3) {
                        Image(systemName: p.symbol).font(.system(size: 13))
                        Text(p.rawValue).font(.system(size: 10, weight: .medium, design: .rounded)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases) { t in
                Button { withAnimation(.easeOut(duration: 0.15)) { tab = t } } label: {
                    Label(t.rawValue, systemImage: t.symbol)
                        .font(.system(size: 11, weight: .semibold, design: .rounded)).lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(tab == t ? ice.opacity(0.22) : .clear))
                        .foregroundStyle(tab == t ? ice : .secondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }

    private var windRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "wind").font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
            Text("Wind").font(.system(size: 12)).frame(width: 74, alignment: .leading)
            Slider(value: $s.wind, in: -1...1).controlSize(.small)
        }
        .help(s.wind < -0.05 ? "Blowing from the right" : (s.wind > 0.05 ? "Blowing from the left" : "Still air"))
    }

    private func friend(_ k: Kind) -> some View {
        let on = s.shows(k)
        return Button { s.toggle(k) } label: {
            VStack(spacing: 3) {
                Image(nsImage: portraits[k] ?? NSImage()).resizable().scaledToFit().frame(height: 46)
                Text(k.title).font(.system(size: 11, weight: .semibold, design: .rounded))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 12).fill(on ? ice.opacity(0.16) : Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? ice.opacity(0.6) : .clear, lineWidth: 1))
            .opacity(on ? 1 : 0.5)
            .saturation(on ? 1 : 0.2)
        }
        .buttonStyle(.plain)
    }

    private func slider(_ title: String, _ icon: String, _ v: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
            Text(title).font(.system(size: 12)).frame(width: 74, alignment: .leading)
            Slider(value: v, in: range).controlSize(.small)
        }
    }

    private func toggle(_ title: String, _ v: Binding<Bool>) -> some View {
        Toggle(isOn: v) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch).controlSize(.mini).font(.system(size: 12))
    }
}
