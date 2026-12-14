import ServiceManagement
import SwiftUI

private let ice = Color(red: 0.42, green: 0.64, blue: 1.0)

struct ControlPanel: View {
    @ObservedObject var s = SnowSettings.shared
    let hero: NSImage
    let portraits: [Kind: NSImage]
    let onQuit: () -> Void
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            presets
            card("Snowfall", "snowflake") {
                slider("Amount", "cloud.snow", $s.amount, 0...1)
                slider("Flake size", "circle.hexagongrid", $s.flakeSize, 0.6...1.8)
                slider("Fall speed", "arrow.down.circle", $s.fallSpeed, 0.4...1.8)
                windRow
            }
            card("Snow piles", "mountain.2") {
                toggle("Snow builds up on windows", $s.accumulate)
                slider("Build-up", "square.stack.3d.up", $s.buildUp, 0...1).disabled(!s.accumulate).opacity(s.accumulate ? 1 : 0.45)
                Button { s.sweep.send() } label: {
                    Label("Sweep it all away", systemImage: "wind").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).controlSize(.small)
            }
            card("Friends", "heart.fill") {
                HStack(spacing: 8) {
                    ForEach(Kind.allCases, id: \.self) { k in friend(k) }
                }
                .disabled(!s.friendsOn).opacity(s.friendsOn ? 1 : 0.45)
                toggle("Friends on the desktop", $s.friendsOn)
                toggle("Snowball fights", $s.fights)
                slider("Size", "arrow.up.left.and.arrow.down.right", $s.friendSize, 0.7...1.7)
                Text("Click a friend to throw a snowball. Watch out, they throw back.")
                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            card("Ambience", "sparkles") {
                toggle("Cursor makes a breeze", $s.cursorBreeze)
                toggle("Soft wind sound", $s.sound)
                slider("Volume", "speaker.wave.2", $s.volume, 0...1).disabled(!s.sound).opacity(s.sound ? 1 : 0.45)
                Toggle("Open at login", isOn: Binding(get: { atLogin }, set: { on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
                    atLogin = SMAppService.mainApp.status == .enabled
                }))
                .toggleStyle(.switch).controlSize(.mini).font(.system(size: 12))
            }
            HStack {
                Text("Hushfall 1.0").font(.system(size: 10.5, design: .rounded)).foregroundStyle(.tertiary)
                Spacer()
                Button("Quit", action: onQuit).buttonStyle(.borderless).font(.system(size: 12))
            }
        }
        .padding(14)
        .frame(width: 336)
        .tint(ice)
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(red: 0.36, green: 0.5, blue: 0.86), Color(red: 0.15, green: 0.2, blue: 0.42)],
                                             startPoint: .top, endPoint: .bottom))
                Image(nsImage: hero).resizable().scaledToFit().padding(3)
            }
            .frame(width: 54, height: 54)
            .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Hushfall").font(.system(size: 21, weight: .bold, design: .rounded))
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

    private var windRow: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Label("Wind", systemImage: "wind").font(.system(size: 12))
                Spacer()
                Text(s.wind < -0.05 ? "← from the right" : (s.wind > 0.05 ? "from the left →" : "still"))
                    .font(.system(size: 10.5, design: .rounded)).foregroundStyle(.secondary)
            }
            Slider(value: $s.wind, in: -1...1).controlSize(.small)
        }
    }

    private func friend(_ k: Kind) -> some View {
        let on = s.shows(k)
        return Button { s.toggle(k) } label: {
            VStack(spacing: 3) {
                Image(nsImage: portraits[k] ?? NSImage()).resizable().scaledToFit().frame(height: 52)
                Text(k.title).font(.system(size: 11, weight: .semibold, design: .rounded))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12).fill(on ? ice.opacity(0.16) : Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? ice.opacity(0.6) : .clear, lineWidth: 1))
            .opacity(on ? 1 : 0.5)
            .saturation(on ? 1 : 0.2)
        }
        .buttonStyle(.plain)
    }

    private func card<C: View>(_ title: String, _ icon: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title.uppercased(), systemImage: icon)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
            content()
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.045)))
    }

    private func slider(_ title: String, _ icon: String, _ v: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
            Text(title).font(.system(size: 12)).frame(width: 74, alignment: .leading)
            Slider(value: v, in: range).controlSize(.small)
        }
    }

    private func toggle(_ title: String, _ v: Binding<Bool>) -> some View {
        Toggle(title, isOn: v).toggleStyle(.switch).controlSize(.mini).font(.system(size: 12))
    }
}
