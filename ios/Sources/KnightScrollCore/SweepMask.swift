/// Silver blade and trail in the original 144 × 96 right-facing knight attack PNGs.
/// Coordinates start at the top left. Mirror the entire frame around the foot pivot.
public enum SweepMask {
    public struct Span: Equatable, Sendable {
        public let y: Int
        public let startX: Int
        /// The first pixel after the span.
        public let endX: Int

        fileprivate init(_ y: Int, _ startX: Int, _ endX: Int) {
            self.y = y
            self.startX = startX
            self.endX = endX
        }
    }

    /// Takes the knight's zero-based attack frame. Only the two striking poses have a sweep.
    public static func spans(for frame: Int) -> [Span] {
        switch frame {
        case 1: firstStrike
        case 2: secondStrike
        default: []
        }
    }

    // The sweep shares #e6e6d4, #c7c7b0 and #868273 with parts of the knight.
    // The helmet touches the sweep on row 51. Keep its shading and the dark outlines intact.
    private static let firstStrike = [
        Span(43, 90, 112), Span(44, 84, 116), Span(45, 81, 118), Span(46, 77, 119),
        Span(47, 74, 121), Span(48, 73, 123), Span(49, 71, 124), Span(50, 69, 82),
        Span(50, 87, 125), Span(51, 68, 80), Span(51, 92, 126), Span(52, 69, 80),
        Span(52, 93, 127), Span(53, 95, 128), Span(54, 96, 128), Span(55, 98, 129),
        Span(56, 100, 130), Span(57, 101, 130), Span(58, 102, 130), Span(59, 103, 131),
        Span(60, 105, 132), Span(61, 105, 132), Span(62, 106, 132), Span(63, 106, 133),
        Span(64, 107, 133), Span(65, 107, 134), Span(66, 107, 134), Span(67, 108, 134),
        Span(68, 108, 134), Span(69, 108, 134), Span(70, 106, 134), Span(71, 106, 134),
        Span(72, 104, 105), Span(72, 106, 134), Span(73, 103, 134), Span(74, 103, 134),
        Span(75, 102, 134), Span(76, 102, 134), Span(77, 104, 133), Span(78, 108, 133),
        Span(79, 110, 133), Span(80, 114, 132), Span(81, 116, 117), Span(81, 118, 132),
        Span(82, 120, 130), Span(83, 124, 130), Span(84, 126, 127),
    ]

    private static let secondStrike = [
        Span(50, 125, 126), Span(51, 124, 127), Span(52, 124, 128), Span(53, 124, 129),
        Span(54, 125, 129), Span(55, 125, 130), Span(56, 125, 131), Span(57, 125, 131),
        Span(58, 125, 131), Span(59, 125, 132), Span(60, 125, 133), Span(61, 125, 133),
        Span(62, 125, 133), Span(63, 125, 134), Span(64, 125, 134), Span(65, 124, 135),
        Span(66, 124, 135), Span(67, 124, 135), Span(68, 123, 135), Span(69, 122, 135),
        Span(70, 121, 135), Span(71, 120, 135), Span(72, 119, 135), Span(73, 118, 135),
        Span(74, 105, 106), Span(74, 115, 135), Span(75, 104, 135), Span(76, 103, 135),
        Span(77, 102, 133), Span(78, 104, 133), Span(79, 106, 133), Span(80, 108, 132),
        Span(81, 110, 132), Span(82, 113, 131), Span(83, 115, 130), Span(84, 117, 129),
        Span(85, 119, 128),
    ]
}
