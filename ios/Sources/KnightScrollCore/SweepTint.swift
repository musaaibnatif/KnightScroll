/// Palette swap in the unscaled source image. The three shades keep the original
/// shadow, midtone and highlight. The normal actor alpha and collision data never change.
public enum SweepTint {
    public static let width = 144
    public static let height = 96

    public static func apply(to rgba: inout [UInt8], blade: Cosmetic, frame: Int, echo: Bool = false) -> Bool {
        let colors: (UInt32, UInt32, UInt32)
        switch blade {
        case .moonsteel: colors = (0x1466de, 0x1dbaff, 0x9cfaff)
        case .ember: colors = (0xce3416, 0xff641b, 0xffd379)
        case .amethyst: colors = (0x833bd0, 0xcc70ff, 0xf9ceff)
        case .silver: colors = (0x98a8c6, 0xe1edff, 0xffffff)
        case .jade: colors = (0x099b6b, 0x1ff299, 0xb1ffe1)
        case .solar: colors = (0xe08e15, 0xffdf21, 0xfffac3)
        default: return false
        }
        let spans = SweepMask.spans(for: frame)
        guard !spans.isEmpty, rgba.count == width * height * 4 else { return false }
        var result = echo ? [UInt8](repeating: 0, count: rgba.count) : rgba
        for span in spans {
            for x in span.startX..<span.endX {
                let i = (span.y * width + x) * 4
                guard rgba[i + 3] == 255 else { return false }
                let color = rgba[i] < 165 ? colors.0 : (rgba[i] < 215 ? colors.1 : colors.2)
                result[i] = UInt8(color >> 16)
                result[i + 1] = UInt8(truncatingIfNeeded: color >> 8)
                result[i + 2] = UInt8(truncatingIfNeeded: color)
                result[i + 3] = 255
            }
        }
        rgba = result
        return true
    }
}
