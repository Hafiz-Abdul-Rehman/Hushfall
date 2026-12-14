import AppKit
import Combine
import SpriteKit
import SwiftUI

/// A see-through layer that sits on the desktop, behind every window.
final class OverlayPanel: NSPanel {
    init(frame: NSRect, level lv: Int = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: lv)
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
    // in front of every window: falling clumps, snowballs in flight
    private var fxPanel: OverlayPanel!
    private var fxView: SKView!
    private let fxScene = SKScene()
    // just above the Dock: ice on the Dock icons
    private var dockPanel: OverlayPanel!
    private var dockView: SKView!
    private let dockScene = DockFrostScene()
    private var lookTimer: Timer?

    private func makeView(_ size: CGSize, fps: Int) -> SKView {
        let v = SKView(frame: NSRect(origin: .zero, size: size))
        v.allowsTransparency = true
        v.ignoresSiblingOrder = true
        v.preferredFramesPerSecond = fps
        return v
    }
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

        fxPanel = OverlayPanel(frame: screen.frame, level: Int(CGWindowLevelForKey(.floatingWindow)))
        fxView = makeView(screen.frame.size, fps: view.preferredFramesPerSecond)
        fxScene.size = screen.frame.size
        fxScene.scaleMode = .resizeFill
        fxScene.backgroundColor = .clear
        fxView.presentScene(fxScene)
        fxPanel.contentView = fxView
        fxPanel.orderFrontRegardless()
        scene.fx = fxScene

        dockPanel = OverlayPanel(frame: screen.frame, level: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        dockView = makeView(screen.frame.size, fps: 30)
        dockScene.size = screen.frame.size
        dockScene.scaleMode = .resizeFill
        dockView.presentScene(dockScene)
        dockPanel.contentView = dockView
        dockPanel.orderFrontRegardless()
        scene.dockHost = dockScene

        // look for the Dock and the desktop icons every couple of seconds
        // icons can only freeze with Accessibility: ask once at launch if it is missing
        if (SnowSettings.shared.frost || SnowSettings.shared.frostDock) && !AX.trusted { AX.ask() }
        // switches in the menu take effect right away
        SnowSettings.shared.objectWillChange
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .sink { [weak self] in self?.lookAround() }
            .store(in: &bag)
        lookTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.lookAround() }
        lookAround()

        let settings = SnowSettings.shared
        settings.$sound.combineLatest(settings.$volume, settings.$fireplace)
            .sink { [weak self] on, v, fp in self?.sound.set(on: on, volume: v, fireplace: fp) }
            .store(in: &bag)

        // Menu bar
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = status.button {
            b.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "Hushfall")
            b.image?.isTemplate = true
            b.target = self
            b.action = #selector(togglePanel(_:))
        }
        let portraits = Dictionary(uniqueKeysWithValues: Kind.allCases.map { ($0, Puppet(kind: $0).snapshot(side: 192)) })
        let hero = Puppet(kind: .button).snapshot(side: 192, happy: true)
        popover.behavior = .transient
        popover.animates = true
        let host = NSHostingController(rootView: ControlPanel(hero: hero, portraits: portraits, onQuit: {
            NSApp.terminate(nil)
        }))
        // the popover must be exactly as tall as the panel, or AppKit clips the top
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.contentSize = host.view.fittingSize

        // Development aid: HUSHFALL_SNAPSHOT=/path.png saves what the layer draws after a while.
        if let path = ProcessInfo.processInfo.environment["HUSHFALL_SNAPSHOT"] {
            let delay = Double(ProcessInfo.processInfo.environment["HUSHFALL_SNAPSHOT_DELAY"] ?? "") ?? 25
            for shot in 0..<12 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + Double(shot) * 0.35) { [weak self] in
                guard let self, let img = Self.windowImage(self.panel) else { return }
                let front = Self.windowImage(self.fxPanel)
                let dockLayer = Self.windowImage(self.dockPanel)
                let path = path.replacingOccurrences(of: ".png", with: "-\(shot).png")
                let out = Paint.image(CGSize(width: img.width, height: img.height), scale: 1) { ctx in
                    ctx.drawLinearGradient(Paint.gradient([Paint.c(0x6d86b8), Paint.c(0x1e2a4a)], [0, 1]),
                                           start: .zero, end: CGPoint(x: 0, y: img.height), options: [])
                    ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
                    if ProcessInfo.processInfo.environment["HUSHFALL_FAKEDOCK"] != nil {
                        // stand-in for the Dock's glass
                        let k = CGFloat(img.width) / self.panel.frame.width
                        let bar = CGRect(x: (self.panel.frame.width - 739) / 2 * k, y: 3 * k, width: 739 * k, height: 59 * k)
                        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 22 * k, cornerHeight: 22 * k, transform: nil))
                        ctx.setFillColor(Paint.c(0x8a7fc0, 0.75)); ctx.fillPath()
                    }
                    if let f = dockLayer { ctx.draw(f, in: CGRect(x: 0, y: 0, width: img.width, height: img.height)) }
                    if let f = front { ctx.draw(f, in: CGRect(x: 0, y: 0, width: img.width, height: img.height)) }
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

    /// Development aid: a picture of one of our own windows exactly as it is on screen.
    static func windowImage(_ w: NSWindow) -> CGImage? {
        typealias F = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(sym, to: F.self)(.null, 1 << 3, UInt32(w.windowNumber), 1 << 3)?.takeRetainedValue()
    }

    private var lastTrust: Bool?

    private func lookAround() {
        guard let screen = NSScreen.screens.first else { return }
        if lastTrust != AX.trusted {
            lastTrust = AX.trusted
            Diag.note("accessibility trusted: \(AX.trusted)")
        }
        var dock = DockTracker.current(screen: screen)
        if ProcessInfo.processInfo.environment["HUSHFALL_FAKEDOCK"] != nil {
            // development aid: pretend the Dock is showing
            let bar = CGRect(x: (screen.frame.width - 739) / 2, y: 3, width: 739, height: 59)
            dock = DockInfo(bar: bar, icons: (0..<12).map { CGRect(x: bar.minX + 20 + CGFloat($0) * 57, y: bar.minY + 7, width: 45, height: 45) })
        }
        let settings = SnowSettings.shared
        scene.dock = settings.dockSnow ? dock : nil
        let frost = SnowSettings.shared.frost
        dockScene.icons = []   // no frost on individual Dock icons; the whole pill freezes instead
        dockScene.bar = settings.frostDock ? dock?.bar : nil
        var icons = frost ? DesktopIcons.current(screenHeight: screen.frame.height) : [:]
        if ProcessInfo.processInfo.environment["HUSHFALL_FAKEICONS"] != nil {
            // development aid: pretend there are a few icons on the desktop
            scene.ice.freezeTime = 8
            for i in 0..<4 { icons["fake\(i)"] = CGRect(x: screen.frame.width - 110, y: screen.frame.height - 140 - CGFloat(i) * 110, width: 60, height: 60) }
        }
        scene.ice.sync(icons)
    }

    @objc private func togglePanel(_ sender: Any?) {
        if popover.isShown { popover.performClose(sender) }
        else if let b = status.button {
            if let v = popover.contentViewController?.view { v.layoutSubtreeIfNeeded(); popover.contentSize = v.fittingSize }
            popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    @objc private func screensChanged() {
        guard let screen = NSScreen.screens.first else { return }
        panel.setFrame(screen.frame, display: true)
        view.frame = NSRect(origin: .zero, size: screen.frame.size)
        scene.size = screen.frame.size
        for (p, v, s) in [(fxPanel!, fxView!, fxScene as SKScene), (dockPanel!, dockView!, dockScene as SKScene)] {
            p.setFrame(screen.frame, display: true)
            v.frame = NSRect(origin: .zero, size: screen.frame.size)
            s.size = screen.frame.size
        }
        lookAround()
        scene.ceiling = screen.visibleFrame.maxY - screen.frame.minY
    }

    @objc private func powerChanged() {
        DispatchQueue.main.async {
            self.view.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
        }
    }
}
