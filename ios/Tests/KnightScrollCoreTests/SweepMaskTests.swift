import Foundation
import XCTest
@testable import KnightScrollCore
#if canImport(ImageIO)
import ImageIO
import CoreGraphics
#endif

final class SweepMaskTests: XCTestCase {
    func testMasksAreDisjointAndPreserveOutlinesAndHelmet() {
        for frame in [0, 3, 4, -1] { XCTAssertTrue(SweepMask.spans(for: frame).isEmpty) }
        for frame in [1, 2] {
            var indices = Set<Int>()
            for span in SweepMask.spans(for: frame) {
                XCTAssertTrue((0..<96).contains(span.y))
                XCTAssertTrue(span.startX >= 0 && span.startX < span.endX && span.endX <= 144)
                for x in span.startX..<span.endX {
                    XCTAssertTrue(indices.insert(span.y * 144 + x).inserted)
                }
            }
            XCTAssertEqual(indices.count, frame == 1 ? 1239 : 480)
            XCTAssertEqual(indices.filter { $0 % 144 >= 110 }.count, frame == 1 ? 766 : 446)
            XCTAssertFalse(indices.contains(51 * 144 + 86))
            XCTAssertFalse(indices.contains(74 * 144 + 99))
            var original = [UInt8](repeating: 255, count: 144 * 96 * 4)
            for i in 0..<(144 * 96) { original[4 * i] = 199 }
            var palettes = Set<Data>()
            for theme in CosmeticTheme.allCases {
                let blade = theme.outfit.blade!
                var tinted = original
                var echo = original
                XCTAssertTrue(SweepTint.apply(to: &tinted, blade: blade, frame: frame))
                XCTAssertTrue(SweepTint.apply(to: &echo, blade: blade, frame: frame, echo: true))
                palettes.insert(Data(tinted))
                var changed = Set<Int>()
                var visibleEcho = Set<Int>()
                for i in 0..<(144 * 96) {
                    let start = 4 * i
                    if tinted[start..<(start + 3)] != original[start..<(start + 3)] { changed.insert(i) }
                    if echo[start + 3] > 0 { visibleEcho.insert(i) }
                    XCTAssertEqual(tinted[start + 3], original[start + 3])
                }
                XCTAssertEqual(changed, indices)
                XCTAssertEqual(visibleEcho, indices)
            }
            XCTAssertEqual(palettes.count, 6)
        }
    }

    func testMismatchFailsWithoutTouchingOriginal() {
        var bytes = [UInt8](repeating: 0, count: 144 * 96 * 4)
        let original = bytes
        XCTAssertFalse(SweepTint.apply(to: &bytes, blade: .moonsteel, frame: 1))
        XCTAssertFalse(SweepTint.apply(to: &bytes, blade: .moonsteel, frame: 0))
        XCTAssertFalse(SweepTint.apply(to: &bytes, blade: .wisp, frame: 1))
        XCTAssertEqual(bytes, original)
    }

    #if canImport(ImageIO)
    /// Independent check on the original PNGs. Palette alone would recolor the helmet.
    func testOriginalPNGPaletteAndGeometry() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        for frame in [1, 2] {
            let file = root.appendingPathComponent("KnightScrollApp/GameAssets/knight_attack_\(frame).png")
            let data = try XCTUnwrap(CGImageSourceCreateWithURL(file as CFURL, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(data, 0, nil))
            XCTAssertEqual(image.width, 144)
            XCTAssertEqual(image.height, 96)
            let context = try XCTUnwrap(CGContext(data: nil, width: 144, height: 96, bitsPerComponent: 8,
                bytesPerRow: 144 * 4, space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 144, height: 96))
            let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            let original = Array(UnsafeBufferPointer(start: pixels, count: 144 * 96 * 4))
            let colors: Set<Int> = [0xe6e6d4, 0xc7c7b0, 0x868273]
            var expected = Set<Int>()
            for y in 0..<96 {
                for x in 0..<144 {
                    let i = 4 * (y * 144 + x)
                    let rgb = (Int(original[i]) << 16) | (Int(original[i+1]) << 8) | Int(original[i+2])
                    let upper = y < 51 || (y <= 52 && (x < 80 || x >= 92)) || (y <= 58 && x >= 95)
                    if colors.contains(rgb) && (x >= 100 || (frame == 1 && upper)) { expected.insert(i) }
                }
            }
            for theme in CosmeticTheme.allCases {
                var pixels = original
                XCTAssertTrue(SweepTint.apply(to: &pixels, blade: try XCTUnwrap(theme.outfit.blade), frame: frame))
                let changed = Set(stride(from: 0, to: pixels.count, by: 4).filter { i in
                    pixels[i..<(i + 3)] != original[i..<(i + 3)]
                })
                XCTAssertEqual(changed, expected)
                XCTAssertTrue(stride(from: 3, to: pixels.count, by: 4).allSatisfy { pixels[$0] == original[$0] })
            }
        }
    }
    #endif
}
