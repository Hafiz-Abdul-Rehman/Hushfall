import AppKit

let args = CommandLine.arguments
if args.count >= 3 && args[1] == "--render-icon" {
    IconRenderer.render(to: args[2])
    exit(0)
}
if args.count >= 3 && args[1] == "--render-sheet" {
    Compose.sheet(to: args[2])
    exit(0)
}

if args.count >= 3 && args[1] == "--render-dmg-art" {
    DMGArt.render(to: args[2])
    exit(0)
}
if args.count >= 3 && args[1] == "--render-toys" {
    // development aid: the three 3D characters side by side, large
    let imgs = Kind.allCases.map { Puppet(kind: $0).snapshot(side: 600) } + [Puppet(kind: .puff).snapshot(side: 600, happy: true)]
    let out = NSImage(size: NSSize(width: 600 * imgs.count, height: 600))
    out.lockFocus()
    NSGradient(colors: [NSColor(calibratedRed: 0.42, green: 0.52, blue: 0.75, alpha: 1), NSColor(calibratedRed: 0.2, green: 0.25, blue: 0.42, alpha: 1)])!
        .draw(in: NSRect(x: 0, y: 0, width: 600 * imgs.count, height: 600), angle: -90)
    for (i, im) in imgs.enumerated() { im.draw(in: NSRect(x: 600 * i, y: 0, width: 600, height: 600)) }
    out.unlockFocus()
    let rep = NSBitmapImageRep(data: out.tiffRepresentation!)!
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
