# Copies the app's own sources for the film and gives the film a hand on the pointer, the clock and the windows. Nothing about how it looks or behaves is changed.
import sys, pathlib
src, out = map(pathlib.Path, sys.argv[1:3]); out.mkdir(parents=True, exist_ok=True)
def sub(s, a, b, n=1):
    assert s.count(a) == n, (a, s.count(a)); return s.replace(a, b)
for p in src.glob('*.swift'):
    if p.name in ('main.swift',): continue
    s = p.read_text()
    if p.name == 'SnowScene.swift':
        s = sub(s, 'NSEvent.mouseLocation', 'Film.pointer')
        s = s.replace('NSEvent.pressedMouseButtons', 'Film.buttons').replace('!NSApp.isActive && ', '')
        s = sub(s, 'let list = WindowTracker.visible(screenHeight: height, ownPID: pid)', 'let list: [WinInfo] = []; _ = (height, pid); if list.isEmpty { return }')
        s = sub(s, 'if needsCastSync { needsCastSync = false; syncCast() }', '')      # the film says who is there
        s += (pathlib.Path(__file__).parent / 'scene_extra.swift').read_text()
    if p.name == 'Settings.swift': s = sub(s, 'private static let d = UserDefaults.standard', 'private static let d = UserDefaults(suiteName: "local.HushfallFilm")!')
    if p.name == 'Canvas.swift':
        s = sub(s, 'fit(NSScreen.screens.first?.backingScaleFactor ?? 2)', 'fit(Film.scale)')
        s = sub(s, '    /// Development aid: what is on the canvas', '    func tick(_ t: TimeInterval) { renderer.update(atTime: t) }\n\n    /// Development aid: what is on the canvas')
    if p.name == 'Easel.swift':
        s = sub(s, 'density: CGFloat = 2', 'density: CGFloat = 4')
        s = sub(s, 'underway += 1', 'underway += 1; Film.drawing += 1')
        s = sub(s, 'DispatchQueue.main.async {\n                    guard let self, self.edition', 'DispatchQueue.main.async {\n                    Film.drawing -= 1\n                    guard let self, self.edition')
    if p.name == 'Puppet.swift': s = sub(s, 'if change < 1 ||', 'if change < 0.02 || false &&')
    if p.name == 'Critter.swift':
        s += '\nextension Critter {\n    func film(to x: CGFloat) { lockT = 0; targetX = x; set(.walk) }\n    func film(rest t: CGFloat) { targetX = nil; set(.idle, for: 99); lockT = t }\n    func film(face f: CGFloat) { facing = f }\n    func film(_ m: Mode, _ t: CGFloat) { targetX = nil; set(m, for: t) }\n    var filmBusy: Bool { mode != .idle }\n    func film(nap: Void) { targetX = nil; set(.sleep) }\n    func film(drop x: CGFloat, from top: CGFloat) { dropIn(x: x, top: top); lockT = 99 }\n}\n'
        s = s.replace('private func set(_ m: Mode', 'fileprivate func set(_ m: Mode').replace('private var targetX', 'fileprivate var targetX').replace('vx = .random(in: -30...30); vy = -40', 'vx = 0; vy = -40')
    if p.name == 'ControlPanel.swift':      # the stage is filmed on its own canvas, right behind this
        s = sub(s, 'color(palette.base)\n', 'Color.clear\n'); s = sub(s, 'StageView(scene: stage, running: state.open && !state.settings)', 'Color.clear')
    if p.name == 'Stage.swift': s += '\nextension StageScene { func film(_ p: CGPoint) { pointer = convert(p, to: world) } }\n'
    (out / p.name).write_text(s)
