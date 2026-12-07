#!/usr/bin/env swift
// TokenDock のアプリアイコンを描いて、AppIcon.appiconset に書き出す。
//
// 画面の端に表示する「リング」をモチーフに、同心円 3 本を重ねたシンプルな
// アイコンを AppKit (Core Graphics) で描画する。macOS のアイコングリッド
// （キャンバス 1024x1024、内容は角の丸い正方形=スクイークル、中央に余白を
// 残して収める）に合わせたサイズと余白にしている。
//
// 使い方: swift scripts/make-icon.swift
// 出力先: TokenDock/Assets.xcassets/AppIcon.appiconset/

import AppKit
import Foundation

let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
let appIconSetURL = repoRoot
    .appendingPathComponent("TokenDock")
    .appendingPathComponent("Assets.xcassets")
    .appendingPathComponent("AppIcon.appiconset")

try? FileManager.default.createDirectory(at: appIconSetURL, withIntermediateDirectories: true)

// macOS の AppIcon に必要なサイズ（point サイズと scale）。
struct IconSpec {
    let pointSize: Int
    let scale: Int
    var pixelSize: Int { pointSize * scale }
    var filename: String { "icon_\(pointSize)x\(pointSize)\(scale == 2 ? "@2x" : "").png" }
}

let specs: [IconSpec] = [
    IconSpec(pointSize: 16, scale: 1),
    IconSpec(pointSize: 16, scale: 2),
    IconSpec(pointSize: 32, scale: 1),
    IconSpec(pointSize: 32, scale: 2),
    IconSpec(pointSize: 128, scale: 1),
    IconSpec(pointSize: 128, scale: 2),
    IconSpec(pointSize: 256, scale: 1),
    IconSpec(pointSize: 256, scale: 2),
    IconSpec(pointSize: 512, scale: 1),
    IconSpec(pointSize: 512, scale: 2),
]

// 1024x1024 のキャンバスで一度だけ描いて、各サイズへリサイズする。
let canvasSize = 1024

func drawIcon(pixelSize: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx

    let scale = CGFloat(pixelSize) / CGFloat(canvasSize)
    let bounds = NSRect(x: 0, y: 0, width: CGFloat(pixelSize), height: CGFloat(pixelSize))

    // macOS のアイコングリッド: スクイークルの角丸は概ね一辺の 22.37%。
    let cornerRadius = bounds.width * 0.2237
    let background = NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius)
    NSColor(calibratedWhite: 0.11, alpha: 1.0).setFill()
    background.fill()

    // 微かな縦グラデーションで深みを出す。
    let gradient = NSGradient(
        starting: NSColor(calibratedWhite: 0.16, alpha: 1.0),
        ending: NSColor(calibratedWhite: 0.08, alpha: 1.0)
    )!
    gradient.draw(in: background, angle: -90)

    // 同心円 3 本（バーのリングと同じ配色: 緑・黄・オレンジ）。
    let center = NSPoint(x: bounds.midX, y: bounds.midY)
    let ringLineWidth = bounds.width * 0.085
    let radii: [CGFloat] = [0.38, 0.27, 0.16].map { $0 * bounds.width }
    let colors: [NSColor] = [
        NSColor(calibratedRed: 0.20, green: 0.78, blue: 0.35, alpha: 1.0), // green
        NSColor(calibratedRed: 0.95, green: 0.78, blue: 0.20, alpha: 1.0), // yellow
        NSColor(calibratedRed: 0.95, green: 0.55, blue: 0.20, alpha: 1.0), // orange
    ]

    for (radius, color) in zip(radii, colors) {
        let ringRect = NSRect(
            x: center.x - radius, y: center.y - radius,
            width: radius * 2, height: radius * 2
        )
        let ringPath = NSBezierPath(ovalIn: ringRect.insetBy(dx: ringLineWidth / 2, dy: ringLineWidth / 2))
        ringPath.lineWidth = ringLineWidth
        color.setStroke()
        ringPath.stroke()
    }

    _ = scale // サイズは Bezier 座標を bounds 基準で描いているので未使用
    return rep
}

func pngData(_ rep: NSBitmapImageRep) -> Data {
    rep.representation(using: .png, properties: [:])!
}

for spec in specs {
    let rep = drawIcon(pixelSize: spec.pixelSize)
    let data = pngData(rep)
    let url = appIconSetURL.appendingPathComponent(spec.filename)
    try! data.write(to: url)
    print("wrote \(url.lastPathComponent) (\(spec.pixelSize)x\(spec.pixelSize))")
}

let contentsJSON = """
{
  "images" : [
    {
      "filename" : "icon_16x16.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "16x16"
    },
    {
      "filename" : "icon_16x16@2x.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "16x16"
    },
    {
      "filename" : "icon_32x32.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "32x32"
    },
    {
      "filename" : "icon_32x32@2x.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "32x32"
    },
    {
      "filename" : "icon_128x128.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "128x128"
    },
    {
      "filename" : "icon_128x128@2x.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "128x128"
    },
    {
      "filename" : "icon_256x256.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "256x256"
    },
    {
      "filename" : "icon_256x256@2x.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "256x256"
    },
    {
      "filename" : "icon_512x512.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "512x512"
    },
    {
      "filename" : "icon_512x512@2x.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "512x512"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
"""

let contentsURL = appIconSetURL.appendingPathComponent("Contents.json")
try! contentsJSON.write(to: contentsURL, atomically: true, encoding: .utf8)
print("wrote Contents.json")
