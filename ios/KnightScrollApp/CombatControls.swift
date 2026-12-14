import KnightScrollCore
import SwiftUI
import UIKit

struct CombatControls: UIViewRepresentable {
    let move: (Int) -> Void
    let jump: () -> Void
    let strike: (Bool) -> Void
    let cooldownReady: Bool

    var simple = false
    var demo: RunnerLesson?
    var cue: RunnerLesson?

    func makeUIView(context: Context) -> CombatPad { CombatPad(simple: simple) }
    func updateUIView(_ pad: CombatPad, context: Context) {
        pad.move = move
        pad.jump = jump
        pad.strike = strike
        pad.cooldownReady = cooldownReady
        pad.demo = demo
        pad.cue = cue
    }
    static func dismantleUIView(_ pad: CombatPad, coordinator: ()) { pad.releaseAll() }
}

private enum Key: CaseIterable {
    case left, right, jump, strike

    var symbol: String {
        switch self {
        case .left: return "chevron.left"
        case .right: return "chevron.right"
        case .jump: return "arrow.up"
        case .strike: return "bolt.fill"
        }
    }

    var label: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        case .jump: return "Jump"
        case .strike: return "Strike"
        }
    }
    var direction: Int {
        switch self {
        case .left: return -1
        case .right: return 1
        default: return 0
        }
    }

    static let spacing: CGFloat = 8
    static let maxWidth: CGFloat = 76

    func frame(in bounds: CGRect, simple: Bool = false) -> CGRect {
        if simple {
            let width = min(116, max(80, bounds.width * 0.14))
            return CGRect(x: self == .jump ? bounds.minX : bounds.maxX - width,
                          y: bounds.minY, width: width, height: bounds.height)
        }
        let width = min(Self.maxWidth, max(44, (bounds.width - 24) / 5.5))
        let x: CGFloat
        switch self {
        case .left: x = bounds.minX
        case .right: x = bounds.minX + width + Self.spacing
        case .jump: x = bounds.maxX - 2 * width - Self.spacing
        case .strike: x = bounds.maxX - width
        }
        return CGRect(x: x, y: bounds.minY, width: width, height: bounds.height)
    }
}

/// Keep each thumb on its original pair. A deliberate slide between action
/// keys lets a player jump and swing without taking a thumb off movement.
private struct PadContact: Equatable {
    private let movement: Bool
    private(set) var key: Key?
    private(set) var striking: Bool

    init?(at point: CGPoint, in bounds: CGRect, keys: [Key], simple: Bool) {
        guard bounds.contains(point), let start = keys.first(where: {
            $0.frame(in: bounds, simple: simple).insetBy(dx: -Key.spacing / 2, dy: 0).contains(point)
        }) else { return nil }
        movement = start.direction != 0
        key = start
        striking = start == .strike
    }

    mutating func slide(to point: CGPoint, in bounds: CGRect, simple: Bool) {
        // The two large buttons are independent. Never turn a drifting thumb
        // into another action or carry a swing across the middle of the road.
        if simple {
            if let key, !key.frame(in: bounds, simple: true).insetBy(dx: -20, dy: -20).contains(point) {
                self.key = nil
                striking = false
            }
            return
        }
        // Leaving the pad releases input. Only movement can resume on re-entry.
        guard key != nil || movement else { return }
        let first: Key = movement ? .left : .jump
        let last: Key = movement ? .right : .strike
        let pair = first.frame(in: bounds).union(last.frame(in: bounds))
        let drift: CGFloat = key == nil ? 0 : 20
        guard pair.insetBy(dx: -drift, dy: -drift).contains(point) else {
            key = nil
            striking = false
            return
        }
        // Hold the previous direction over the seam. Action keys require a
        // further 8 pt of travel so a little drift can't trigger a jump.
        let threshold = Key.spacing / 2 + (movement ? 0 : 8)
        guard key == nil || abs(point.x - pair.midX) >= threshold else { return }
        key = point.x < pair.midX ? first : last
        if key == .strike { striking = true }
    }
}

private final class KeyFace: UIControl {
    let key: Key
    private let simple: Bool
    var activate: (() -> Void)?
    weak var pad: CombatPad?
    private let symbol: UIImageView
    private let name = UILabel()
    private var engaged = false
    private var ready = true
    private static let panel = UIImage(named: "IronPanel")?.resizableImage(
        withCapInsets: UIEdgeInsets(top: 18, left: 18, bottom: 18, right: 18), resizingMode: .stretch
    )

    init(_ key: Key, simple: Bool) {
        self.key = key
        self.simple = simple
        let config = UIImage.SymbolConfiguration(pointSize: simple ? 24 : 19, weight: .bold)
        symbol = UIImageView(image: UIImage(systemName: key.symbol, withConfiguration: config))
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        isAccessibilityElement = true
        let title = simple && key == .strike ? "Hit" : key.label
        accessibilityLabel = title
        accessibilityTraits = [.button]
        accessibilityIdentifier = "control-" + title.lowercased()
        if key == .strike {
            accessibilityHint = simple ? "Hold to keep swinging" : "Activate to hold Strike. Activate again to release."
        }
        if key.direction != 0 { accessibilityHint = "Activate to start or stop moving." }
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        name.text = title.uppercased()
        name.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(
            for: MarchStyle.uiFont(simple ? 15 : 12), maximumPointSize: simple ? 19 : 14
        )
        name.adjustsFontForContentSizeCategory = true
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.75
        if simple && key == .strike {
            symbol.image = UIImage(named: "Hud-damage")
            symbol.layer.magnificationFilter = .nearest
            symbol.layer.minificationFilter = .nearest
        }
        name.textAlignment = .center
        symbol.contentMode = .scaleAspectFit
        addSubview(symbol)
        addSubview(name)
        light(false)
    }

    required init?(coder: NSCoder) { fatalError("Use init(_:)") }

    func showReady(_ ready: Bool) {
        guard key == .strike else { return }
        self.ready = ready
        accessibilityValue = ready ? "Ready" : "Recovering"
        if simple {
            // Keep the sword recognizable during recovery.
            symbol.alpha = ready ? 1 : 0.55
        } else {
            let sprite = ready ? key.symbol : "hourglass"
            let config = UIImage.SymbolConfiguration(pointSize: 19, weight: .bold)
            symbol.image = UIImage(systemName: sprite, withConfiguration: config)
        }
        setNeedsDisplay()
    }

    func light(_ pressed: Bool, demo: Bool = false) {
        // Demonstrations light the frame without announcing a false press.
        accessibilityTraits = pressed ? [.button, .selected] : [.button]
        engaged = pressed || demo
        let highlight = Self.color(key == .strike ? 0xffdc82 : 0xf0deb8)
        symbol.tintColor = engaged ? Self.color(0xffdc82) : highlight
        name.textColor = symbol.tintColor
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width >= 20, bounds.height >= 20 else { return }
        if let panel = Self.panel {
            context.interpolationQuality = .none
            panel.draw(in: bounds)
        } else {
            context.setFillColor(Self.color(0x18161e).cgColor)
            context.fill(bounds)
        }
        if engaged {
            context.setFillColor(Self.color(0x3c241a).withAlphaComponent(0.7).cgColor)
            context.fill(bounds.insetBy(dx: 9, dy: 9))
        }
        if simple && engaged {
            // Show the response around the thumb, including on silent devices.
            context.setStrokeColor(Self.color(0xffdc82).cgColor)
            context.stroke(bounds.insetBy(dx: 2, dy: 2), width: 4)
        }
        if simple || engaged || (key == .strike && ready) {
            context.setStrokeColor(Self.color(0xdcae58).cgColor)
            context.stroke(bounds.insetBy(dx: 8, dy: 8), width: 1)
        }
    }

    private static func color(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let labelHeight = max(simple ? 18 : 16, ceil(name.font.lineHeight))
        let symbolHeight = min(simple ? 28 : 21, max(12, bounds.height - labelHeight - 17))
        let top = (bounds.height - symbolHeight - labelHeight - 1) / 2
        symbol.frame = CGRect(x: 0, y: top, width: bounds.width, height: symbolHeight)
        name.frame = CGRect(x: 9, y: symbol.frame.maxY + 1, width: max(0, bounds.width - 18), height: labelHeight)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        pad?.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        pad?.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        pad?.touchesEnded(touches, with: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        pad?.touchesCancelled(touches, with: event)
    }

    override func accessibilityActivate() -> Bool { activate?(); return true }
}

final class CombatPad: UIView {
    static let maxClusterWidth = 2 * Key.maxWidth + Key.spacing

    var move: (Int) -> Void = { _ in }
    var jump: () -> Void = {}
    var strike: (Bool) -> Void = { _ in }
    var cooldownReady = true {
        didSet {
            if cooldownReady != oldValue { faces[.strike]?.showReady(cooldownReady) }
        }
    }
    private let simple: Bool
    private let keys: [Key]
    private var promptedLesson: RunnerLesson?
    // A quick suggestion highlights a button. It must never send a touch
    // or repeat the spoken cart tutorial when the knight meets a new enemy.
    var cue: RunnerLesson? {
        didSet {
            guard oldValue != cue else { return }
            refresh()
            faces[.jump]?.accessibilityHint = cue == .jump ? "Jump now" : nil
            faces[.strike]?.accessibilityHint = cue == .hit ? "Hit now" : "Hold to keep swinging"
        }
    }
    var demo: RunnerLesson? {
        didSet {
            guard oldValue != demo else { return }
            refresh()
            // A visual hint can pulse several times. Speak it only once at each stop.
            guard let demo, promptedLesson != demo else { return }
            promptedLesson = demo
            if demo == .jump { faces[.jump]?.accessibilityValue = "Tap to jump" }
            if UIAccessibility.isVoiceOverRunning {
                let cue = demo == .jump ? "Jump over the cart." : "Hit the skeleton."
                UIAccessibility.post(notification: .announcement, argument: cue)
            }
        }
    }
    private var faces: [Key: KeyFace] = [:]
    // Keep the most recently engaged direction last so a second thumb can override the first.
    private var held: [(touch: UITouch, contact: PadContact)] = []
    private var accessibleDirection: Key?
    private var accessibleStrike = false
    private var currentStrike = false
    private var currentDirection = 0

    init(simple: Bool) {
        self.simple = simple
        keys = simple ? [.jump, .strike] : Key.allCases
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        isAccessibilityElement = false
        for key in keys {
            let face = KeyFace(key, simple: simple)
            face.pad = self
            face.showReady(cooldownReady)
            face.activate = { [weak self] in self?.accessibilityPress(key) }
            faces[key] = face
            addSubview(face)
        }
        accessibilityElements = keys.compactMap { faces[$0] }
    }

    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        for key in keys {
            faces[key]?.frame = key.frame(in: bounds, simple: simple)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { releaseAll() }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard let contact = PadContact(at: touch.location(in: self), in: bounds, keys: keys, simple: simple) else { continue }
            held.append((touch, contact))
            if contact.key == .jump { requestJump() }
        }
        refresh()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        var changed = false
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard let index = held.firstIndex(where: { $0.touch === touch }) else { continue }
            var contact = held[index].contact
            contact.slide(to: touch.location(in: self), in: bounds, simple: simple)
            guard contact != held[index].contact else { continue }
            held.remove(at: index)
            held.append((touch, contact))
            if contact.key == .jump { requestJump() }
            changed = true
        }
        if changed { refresh() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches) }

    func releaseAll() {
        held.removeAll()
        accessibleDirection = nil
        accessibleStrike = false
        refresh()
    }

    private func release(_ touches: Set<UITouch>) {
        held.removeAll { touches.contains($0.touch) }
        refresh()
    }

    private func requestJump() {
        faces[.jump]?.accessibilityValue = nil
        jump()
    }

    private func accessibilityPress(_ key: Key) {
        switch key {
        case .left, .right: accessibleDirection = accessibleDirection == key ? nil : key
        case .jump: requestJump()
        case .strike where simple:
            // The scene buffers this single press just like a quick tap.
            strike(true)
            strike(false)
        case .strike: accessibleStrike.toggle()
        }
        refresh()
    }

    private func refresh() {
        let active = held.last { ($0.contact.key?.direction ?? 0) != 0 }?.contact.key ?? accessibleDirection
        let direction = active?.direction ?? 0
        if direction != currentDirection {
            currentDirection = direction
            move(direction)
        }
        let isStriking = held.contains { $0.contact.striking } || accessibleStrike
        if currentStrike != isStriking {
            currentStrike = isStriking
            strike(isStriking)
        }
        for (key, face) in faces {
            switch key {
            case .left, .right: face.light(active == key)
            case .jump: face.light(held.contains { $0.contact.key == .jump }, demo: (demo ?? cue) == .jump)
            case .strike: face.light(isStriking, demo: (demo ?? cue) == .hit)
            }
        }
    }
}
