import AppKit
import Combine
import SpriteKit
import SwiftUI

/// A see-through layer that sits on the desktop, behind every window.
final class OverlayPanel: NSPanel {
    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class SnowView: SKView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var status: NSStatusItem!
    private let popover = NSPopover()
    private var panel: OverlayPanel!
    private var view: SnowView!
    private var scene: SnowScene!
    private let sound = WindSound()
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ n: Notification) {
        let screen = NSScreen.screens.first!
        panel = OverlayPanel(frame: screen.frame)
        view = SnowView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.allowsTransparency = true
        view.ignoresSiblingOrder = true
        view.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
        scene = SnowScene(size: screen.frame.size)
        scene.scaleMode = .resizeFill
        scene.panel = panel
        scene.sound = sound
        scene.ceiling = screen.visibleFrame.maxY - screen.frame.minY
        view.presentScene(scene)
        panel.contentView = view
        panel.orderFrontRegardless()

        let settings = SnowSettings.shared
        settings.$sound.combineLatest(settings.$volume)
            .sink { [weak self] on, v in self?.sound.set(on: on, volume: v) }
            .store(in: &bag)

        // Menu bar
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = status.button {
            b.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "Hushfall")
            b.image?.isTemplate = true
            b.target = self
            b.action = #selector(togglePanel(_:))
        }
        let portraits = Dictionary(uniqueKeysWithValues: Kind.allCases.map { ($0, Compose.portrait(Rig.make($0), side: 64)) })
        let hero = Compose.portrait(Rig.make(.button), side: 64, happy: true)
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(rootView: ControlPanel(hero: hero, portraits: portraits, onQuit: {
            NSApp.terminate(nil)
        }))

        // Development aid: HUSHFALL_SNAPSHOT=/path.png saves what the layer draws after a while.
        if let path = ProcessInfo.processInfo.environment["HUSHFALL_SNAPSHOT"] {
            let delay = Double(ProcessInfo.processInfo.environment["HUSHFALL_SNAPSHOT_DELAY"] ?? "") ?? 25
            for shot in 0..<12 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + Double(shot) * 0.35) { [weak self] in
                guard let self, let tex = self.view.texture(from: self.scene) else { return }
                let path = path.replacingOccurrences(of: ".png", with: "-\(shot).png")
                let img = tex.cgImage()
                let out = Paint.image(CGSize(width: img.width, height: img.height), scale: 1) { ctx in
                    ctx.drawLinearGradient(Paint.gradient([Paint.c(0x6d86b8), Paint.c(0x1e2a4a)], [0, 1]),
                                           start: .zero, end: CGPoint(x: 0, y: img.height), options: [])
                    ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
                }
                try? NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            }
        }

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(powerChanged),
                                               name: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil)
    }

    @objc private func togglePanel(_ sender: Any?) {
        if popover.isShown { popover.performClose(sender) }
        else if let b = status.button {
            popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    @objc private func screensChanged() {
        guard let screen = NSScreen.screens.first else { return }
        panel.setFrame(screen.frame, display: true)
        view.frame = NSRect(origin: .zero, size: screen.frame.size)
        scene.size = screen.frame.size
        scene.ceiling = screen.visibleFrame.maxY - screen.frame.minY
    }

    @objc private func powerChanged() {
        DispatchQueue.main.async {
            self.view.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
        }
    }
}
