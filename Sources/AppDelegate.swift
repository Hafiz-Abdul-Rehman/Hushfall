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
        animationBehavior = .none
        isReleasedWhenClosed = false
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class SnowView: SKView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var before: NSRunningApplication?
    private var status: NSStatusItem!
    private let popover = NSPopover()
    private let panelState = PanelState()
    private var panel: OverlayPanel!
    private var canvas: Canvas!
    private var scene: SnowScene!
    private let sound = WindSound()
    /// In front of every window: falling clumps, snowballs in flight. Only there while something is.
    private var fxPanel: OverlayPanel!
    private var fxCanvas: Canvas?
    private var fxEmpty: TimeInterval = 0
    private let fxScene = FriendOverlayScene()
    /// Just above the Dock: its snow and its ice. No bigger than that.
    private var dockPanel: OverlayPanel!
    private var dockCanvas: Canvas?
    private let dockScene = DockFrostScene()
    private var dockTurn = 0
    /// One clock for everything on the desktop.
    private var link: CADisplayLink!
    private var pace: Float = 0
    private var lookTimer: Timer?
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ n: Notification) {
        let screen = NSScreen.screens.first!
        panel = OverlayPanel(frame: screen.frame)
        scene = SnowScene(size: screen.frame.size)
        scene.panel = panel
        scene.sound = sound
        scene.ceiling = screen.visibleFrame.maxY - screen.frame.minY
        scene.coverChanged = { [weak self] in self?.restWhenHidden() }
        let flurry = Flurry(tiles: SnowScene.flakeArt())
        scene.flurry = flurry
        scene.begin()
        canvas = Canvas(frame: NSRect(origin: .zero, size: screen.frame.size), scene: scene)
        canvas.flurry = flurry
        connect(canvas, inFront: false)
        panel.contentView = canvas
        panel.orderFrontRegardless()

        fxPanel = OverlayPanel(frame: screen.frame, level: Int(CGWindowLevelForKey(.floatingWindow)))
        fxScene.world = scene
        fxScene.size = screen.frame.size
        fxScene.backgroundColor = .clear
        scene.fx = fxScene
        scene.frontPanel = fxPanel

        dockPanel = OverlayPanel(frame: .zero, level: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        dockScene.begin()
        scene.dockHost = dockScene

        link = canvas.displayLink(target: self, selector: #selector(tick))
        setPace(60)
        link.add(to: .main, forMode: .common)

        // look for the Dock and the desktop icons every couple of seconds
        // (icons only freeze with Accessibility, which is asked for in Settings, never at launch)
        // switches in the menu take effect right away
        SnowSettings.shared.objectWillChange
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .sink { [weak self] in self?.lookAround() }
            .store(in: &bag)
        lookTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.lookAround() }
        lookTimer?.tolerance = 0.5
        lookAround()

        let settings = SnowSettings.shared
        settings.$sound.combineLatest(settings.$volume, settings.$fireplace)
            .sink { [weak self] on, v, fp in self?.sound.set(on: on, volume: v, fireplace: fp) }
            .store(in: &bag)
        settings.objectWillChange.receive(on: DispatchQueue.main).prepend(()).sink { [weak self] in
            let raining = settings.season == .rain && !settings.paused
            self?.sound.weather(rain: raining ? Float(settings.storm ? 1 : max(0.05, settings.amount)) : 0, storm: Storm.on)
        }.store(in: &bag)
        Storm.shared.strikes.sink { [weak self] in self?.sound.thunder($0) }.store(in: &bag)

        // Menu bar
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = status.button {
            b.target = self
            b.action = #selector(togglePanel(_:))
        }
        settings.$season.combineLatest(settings.$storm).map { $0 == .rain && $1 ? "cloud.bolt.rain.fill" : $0.symbol }.removeDuplicates().sink { [weak self] symbol in
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Hushfall")
            image?.isTemplate = true
            self?.status.button?.image = image
        }.store(in: &bag)
        // making the popover takes a moment, so it starts when the pointer reaches the icon rather than at the click
        if let b = status.button {
            b.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
        popover.delegate = self
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = ControlPanel.size

        // Development aid: HUSHFALL_SNAPSHOT=/path.png saves what the layer draws after a while.
        if let path = ProcessInfo.processInfo.environment["HUSHFALL_SNAPSHOT"] {
            let delay = Double(ProcessInfo.processInfo.environment["HUSHFALL_SNAPSHOT_DELAY"] ?? "") ?? 25
            for shot in 0..<12 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + Double(shot) * 0.35) { [weak self] in
                guard let self, let img = self.canvas.snapshot() else { return }
                let front = self.fxCanvas?.snapshot(), dockLayer = self.dockCanvas?.snapshot(), dockAt = self.dockPanel.frame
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
                    if let f = dockLayer { ctx.draw(f, in: CGRect(x: dockAt.minX * 2, y: dockAt.minY * 2, width: CGFloat(f.width), height: CGFloat(f.height))) }
                    if let f = front { ctx.draw(f, in: CGRect(x: 0, y: 0, width: img.width, height: img.height)) }
                }
                try? NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            }
        }

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(restWhenHidden),
                                               name: NSWindow.didChangeOcclusionStateNotification, object: panel)
    }

    private func connect(_ c: Canvas, inFront: Bool) {
        c.press = { [weak self] p, e in self?.scene.beginPress(at: p, time: e.timestamp, inFront: inFront) }
        c.drag = { [weak self] p, e in self?.scene.drag(to: p, time: e.timestamp) }
        c.release = { [weak self] p, e in self?.scene.endPress(at: p, time: e.timestamp, trick: !inFront && e.modifierFlags.contains(.option)) }
    }

    // MARK: - The clock

    /// Drifting snow needs thirty pictures a second. Anything in the hand gets sixty.
    private func setPace(_ fps: Float) {
        guard fps != pace else { return }
        pace = fps
        link.preferredFrameRateRange = CAFrameRateRange(minimum: fps, maximum: fps, preferred: fps)
        scene.beat = CGFloat(fps)
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        canvas.draw(at: now)
        showFront(now)
        // ice and glitter on the Dock change slowly
        dockTurn += 1
        if let dockCanvas, dockTurn >= Int(pace / 10) || dockScene.restless { dockTurn = 0; dockCanvas.draw(at: now) }
        setPace(scene.lively ? 60 : 30)
    }

    private func showFront(_ now: TimeInterval) {
        if !fxScene.children.isEmpty {
            fxEmpty = now
            if fxCanvas == nil {
                let c = Canvas(frame: NSRect(origin: .zero, size: fxPanel.frame.size), scene: fxScene)
                connect(c, inFront: true)
                fxCanvas = c
                fxPanel.contentView = c
            }
            fxCanvas?.draw(at: now)
            if !fxPanel.isVisible { fxPanel.orderFrontRegardless() }
        } else if let c = fxCanvas {
            if fxPanel.isVisible { c.draw(at: now); fxPanel.orderOut(nil) }
            // its buffers are the size of the screen: give them back once things have settled
            if now - fxEmpty > 4 { fxPanel.contentView = nil; fxCanvas = nil }
        }
    }

    /// The Dock's layer covers the Dock and a little above it.
    private func fitDock(_ bar: CGRect?, on screen: NSScreen) {
        guard let bar, SnowSettings.shared.season == .winter else {
            if dockCanvas != nil { dockPanel.orderOut(nil); dockPanel.contentView = nil; dockCanvas = nil }
            return
        }
        let box = CGRect(x: bar.minX - 24, y: 0, width: bar.width + 48, height: bar.maxY + 64).integral
        guard dockCanvas == nil || dockScene.size != box.size || dockScene.origin.x != box.minX + screen.frame.minX else { return }
        dockScene.origin = screen.frame.origin
        dockScene.size = box.size
        dockScene.anchorPoint = CGPoint(x: -box.minX / box.width, y: -box.minY / box.height)
        dockPanel.setFrame(box.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY), display: false)
        let c = Canvas(frame: NSRect(origin: .zero, size: box.size), scene: dockScene)
        dockCanvas = c
        dockPanel.contentView = c
        dockPanel.orderFrontRegardless()
    }

    /// Nothing is drawn while nobody can see it: windows covering the whole desktop, a full screen app, a sleeping display.
    @objc private func restWhenHidden() {
        let hidden = (!panel.occlusionState.contains(.visible) || scene.buried) && fxScene.children.isEmpty && !SnowScene.bare
        if hidden { scene.glance() }          // still has to notice when the desktop comes back
        if link.isPaused != hidden { link.isPaused = hidden }
        lookTimer?.fireDate = Date(timeIntervalSinceNow: hidden ? 0.7 : 2)
    }

    private var lastTrust: Bool?

    private func lookAround() {
        restWhenHidden()
        Storm.shared.tick()       // with the desktop covered there is nothing to see, but thunder can still be heard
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
        let winter = settings.season == .winter
        let frost = winter && settings.frost
        fitDock(settings.dockSnow || settings.frostDock ? dock?.bar : nil, on: screen)
        dockScene.icons = []   // no frost on individual Dock icons; the whole pill freezes instead
        dockScene.bar = winter && settings.frostDock ? dock?.bar : nil
        var icons = frost ? DesktopIcons.current(screenHeight: screen.frame.height) : [:]
        if winter && ProcessInfo.processInfo.environment["HUSHFALL_FAKEICONS"] != nil {
            // development aid: pretend there are a few icons on the desktop
            scene.ice.freezeTime = 8
            for i in 0..<4 { icons["fake\(i)"] = CGRect(x: screen.frame.width - 110, y: screen.frame.height - 140 - CGFloat(i) * 110, width: 60, height: 60) }
        }
        scene.ice.sync(icons)
    }

    @objc private func togglePanel(_ sender: Any?) {
        if popover.isShown { popover.performClose(sender) }
        else if let b = status.button {
            furnish()
            panelState.settings = false
            panelState.open = true
            before = NSWorkspace.shared.frontmostApplication
            NSApp.activate(ignoringOtherApps: true)      // so its controls draw as active
            popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    /// The popover's little world, its five friends and its globes are made when it is wanted, and put away a while after.
    private var putAway: DispatchWorkItem?
    private func furnish() {
        putAway?.cancel()
        guard popover.contentViewController == nil else { return }
        let host = NSHostingController(rootView: ControlPanel(state: panelState, stage: StageScene(size: StageScene.full), onQuit: { NSApp.terminate(nil) }))
        // the popover must be exactly as tall as the panel, or AppKit clips the top
        host.sizingOptions = []
        popover.contentViewController = host
        popover.contentSize = ControlPanel.size
    }

    func popoverDidClose(_ notification: Notification) {
        panelState.open = false
        // hand the keyboard back to whatever was being used
        if NSApp.isActive { before?.activate() }
        before = nil
        clearLater()
    }

    private func clearLater() {
        putAway?.cancel()
        let job = DispatchWorkItem { [weak self] in
            guard let self, !self.popover.isShown else { return }
            self.popover.contentViewController = nil
        }
        putAway = job
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: job)
    }

    @objc(mouseEntered:) func mouseEntered(_ e: NSEvent) {
        guard !popover.isShown else { return }
        furnish()
        clearLater()
    }
    @objc(mouseExited:) func mouseExited(_ e: NSEvent) {}

    @objc private func screensChanged() {
        guard let screen = NSScreen.screens.first else { return }
        for p in [panel!, fxPanel!] { p.setFrame(screen.frame, display: true) }
        canvas.frame = NSRect(origin: .zero, size: screen.frame.size)
        fxCanvas?.frame = canvas.frame
        scene.size = screen.frame.size
        fxScene.size = screen.frame.size
        dockCanvas = nil
        lookAround()
        scene.ceiling = screen.visibleFrame.maxY - screen.frame.minY
    }
}
