import CoreGraphics
import CoreText
import Foundation

/// What the system's emoji font can draw, and drawing the first emoji once before the picker
/// opens (docs/DESIGN.md §4.12). Core may not import CoreText, so the catalog asks here.
///
/// Nothing here touches the main actor. Both are called while the catalog is loaded at launch.
nonisolated enum EmojiGlyphs {
    /// The one font every check lays out with. The size does not matter for the check.
    ///
    /// `nonisolated(unsafe)` because CTFont is not marked `Sendable`. It is safe all the same:
    /// a CTFont cannot be changed once it is made, and CoreText documents fonts as safe to use
    /// from several threads at once.
    private nonisolated(unsafe) static let emojiFont = CTFontCreateWithName(
        "AppleColorEmoji" as CFString, 32, nil)

    /// Whether this Mac draws the sequence as one emoji.
    ///
    /// A sequence newer than the font comes out of CoreText in pieces: drawn by another font,
    /// as a missing glyph, or as two or more emoji side by side (a newer ZWJ sequence falls
    /// apart into the emoji it is joined from). So the emoji counts as drawable when the emoji
    /// font draws all of it, no glyph is the missing glyph 0, and exactly one glyph moves the
    /// pen on. Only one: a couple whose two people have different tones is two glyphs laid
    /// over each other, and the second has no advance.
    static func canDraw(_ emoji: String) -> Bool {
        let line = makeLine(emoji, font: emojiFont)
        let runs = CTLineGetGlyphRuns(line) as! [CTRun]

        var advancingGlyphCount = 0
        for run in runs {
            let runAttributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = runAttributes[kCTFontAttributeName] as! CTFont
            let fontName = CTFontCopyPostScriptName(runFont) as String
            if fontName != "AppleColorEmoji" {
                return false
            }

            let glyphCount = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: glyphCount)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            if glyphs.contains(0) {
                return false
            }

            var advances = [CGSize](repeating: .zero, count: glyphCount)
            CTRunGetAdvances(run, CFRange(location: 0, length: 0), &advances)
            for advance in advances where advance.width > 0.5 {
                advancingGlyphCount += 1
            }
        }
        return advancingGlyphCount == 1
    }

    /// Draws the emoji once into a bitmap that is thrown away, so that the picker's first
    /// frame finds them drawn already. The first drawing of a colour emoji decodes its
    /// picture from the font: 40 of them measured 17 to 43 ms the first time and 1 to 2 ms
    /// after that.
    ///
    /// UNVERIFIED: that SwiftUI's `Text` draws from the same cache as CoreText here. The cache
    /// is CoreText's, by font, size and scale, so the emoji are drawn at the picker's point
    /// size and at the screen's scale.
    @concurrent static func warm(_ emoji: [String], pointSize: CGFloat, scale: CGFloat) async {
        let font = CTFontCreateCopyWithAttributes(emojiFont, pointSize, nil, nil)
        // Room for one emoji. Each is drawn over the one before: only the drawing counts.
        let side = Int((pointSize * 2 * scale).rounded(.up))
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        guard
            let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)
        else {
            return
        }
        context.scaleBy(x: scale, y: scale)

        for character in emoji {
            let line = makeLine(character, font: font)
            context.textPosition = CGPoint(x: 0, y: pointSize / 2)
            CTLineDraw(line, context)
        }
    }

    private static func makeLine(_ text: String, font: CTFont) -> CTLine {
        let attributes = [kCTFontAttributeName: font] as CFDictionary
        let attributedText = CFAttributedStringCreate(nil, text as CFString, attributes)!
        return CTLineCreateWithAttributedString(attributedText)
    }
}
