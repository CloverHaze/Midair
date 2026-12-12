// Renders Resources/Icon/icon.svg (the source of truth) into the AppIcon asset catalog.
// Usage: swift scripts/make-icon.swift   (run from the repo root)
import AppKit

let fm = FileManager.default
guard let svg = fm.contents(atPath: "Resources/Icon/icon.svg"), let image = NSImage(data: svg) else {
    fatalError("Couldn't load Resources/Icon/icon.svg")
}
let dir = "Resources/Assets.xcassets/AppIcon.appiconset"
try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
var entries: [String] = []
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let name = "icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name)"))
        entries.append("    { \"idiom\" : \"mac\", \"scale\" : \"\(scale)x\", \"size\" : \"\(base)x\(base)\", \"filename\" : \"\(name)\" }")
    }
}
let contents = "{\n  \"images\" : [\n\(entries.joined(separator: ",\n"))\n  ],\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n"
try contents.write(toFile: "\(dir)/Contents.json", atomically: true, encoding: .utf8)
try "{\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n"
    .write(toFile: "Resources/Assets.xcassets/Contents.json", atomically: true, encoding: .utf8)
print("Rendered \(entries.count) PNGs from icon.svg")
