import AppKit
import SwiftUI
import Testing
import OustDesignSystem
@testable import FeatureMenuBar

@Suite(.serialized) @MainActor struct MenuPanelSurfaceTests {
    @Test(arguments: [false, true]) func backgroundCannotWashOutSurface(_ reduce: Bool) throws {
        var pixels: [NSColor] = []
        for paper in [Color.black, Color.white, Color.green, Color.purple] {
            let image = try #require(ImageRenderer(content: ZStack {
                paper
                MenuPanelSurface(reduceTransparency: reduce)
            }.frame(width: 32, height: 32)).cgImage)
            let pixel = try #require(NSBitmapImageRep(cgImage: image).colorAt(x: 16, y: 16)?.usingColorSpace(.sRGB))
            #expect(pixel.alphaComponent > 0.99)
            func linear(_ x: CGFloat) -> CGFloat {
                x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            let luminance = 0.2126 * linear(pixel.redComponent) + 0.7152 * linear(pixel.greenComponent) + 0.0722 * linear(pixel.blueComponent)
            // Le composite SwiftUI peut être linéaire : contrôler le contraste
            // final plutôt qu'imposer une interpolation supposée des canaux.
            let secondary = linear(210.0 / 255.0)
            #expect((secondary + 0.05) / (luminance + 0.05) >= 4.5)
            pixels.append(pixel)
        }
        let spread = abs(pixels[0].redComponent - pixels[1].redComponent)
        #expect(spread < (reduce ? 0.01 : 0.20))
    }
    @Test(arguments: [false, true]) func actualOfflineStatusIsReadable(_ reduce: Bool) throws {
        for paper in [Color.black, Color.white, Color.gray, Color.purple, Color.green] {
            let renderer = ImageRenderer(content: ZStack {
                paper
                MenuPanelSurface(reduceTransparency: reduce)
                DisconnectedBatteryStatus().frame(width: 180, height: 32).batteryCard()
            }.frame(width: 240, height: 72).environment(\.colorScheme, .dark))
            renderer.scale = 3
            let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
            func luminance(_ x: Int, _ y: Int) throws -> Double {
                let c = try #require(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                func linear(_ v: CGFloat) -> Double { v <= 0.04045 ? Double(v / 12.92) : pow(Double((v + 0.055) / 1.055), 2.4) }
                return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
            }
            var foreground: Double = 0
            for y in 80..<136 { for x in 180..<540 { foreground = max(foreground, try luminance(x, y)) } }
            let background = try luminance(100, 108)
            #expect((foreground + 0.05) / (background + 0.05) >= 4.5)
        }
    }
}
