import SwiftUI
import UIKit

struct CombatControls: UIViewRepresentable {
    let move: (Int) -> Void
    let jump: () -> Void
    let strike: (Bool) -> Void
    let cooldownReady: Bool

    func makeUIView(context: Context) -> CombatPad { CombatPad() }
    func updateUIView(_ pad: CombatPad, context: Context) {
        pad.move = move
        pad.jump = jump
        pad.strike = strike
        pad.cooldownReady = cooldownReady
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
}

private final class KeyFace: UIControl {
    let key: Key
    var activate: (() -> Void)?
    weak var pad: CombatPad?
    private let symbol: UIImageView
    private let name = UILabel()

    init(_ key: Key) {
        self.key = key
        let config = UIImage.SymbolConfiguration(pointSize: 19, weight: .bold)
        symbol = UIImageView(image: UIImage(systemName: key.symbol, withConfiguration: config))
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityLabel = key.label
        accessibilityTraits = [.button]
        accessibilityIdentifier = "control-" + key.label.lowercased()
        if key == .strike { accessibilityHint = "Activate to hold Strike. Activate again to release." }
        if key.direction != 0 { accessibilityHint = "Activate to start or stop moving." }
        layer.cornerRadius = 12
        layer.borderWidth = 1
        name.text = key.label
        name.font = .systemFont(ofSize: 12, weight: .semibold)
        name.textAlignment = .center
        symbol.contentMode = .scaleAspectFit
        addSubview(symbol)
        addSubview(name)
        light(false)
    }

    required init?(coder: NSCoder) { fatalError("Use init(_:)") }

    func showReady(_ ready: Bool) {
        guard key == .strike else { return }
        accessibilityValue = ready ? "Ready" : "Recovering"
        let sprite = ready ? key.symbol : "hourglass"
        let config = UIImage.SymbolConfiguration(pointSize: 19, weight: .bold)
        symbol.image = UIImage(systemName: sprite, withConfiguration: config)
    }

    func light(_ on: Bool) {
        let brass = UIColor(red: 0.96, green: 0.77, blue: 0.49, alpha: 1)
        let pale = UIColor(red: 0.98, green: 0.96, blue: 0.89, alpha: 1)
        let accent = key == .strike ? brass : pale
        backgroundColor = on ? accent : UIColor(white: 0.06, alpha: 0.85)
        symbol.tintColor = on ? .black : accent
        name.textColor = on ? .black : accent
        layer.borderColor = accent.withAlphaComponent(on ? 1 : 0.65).cgColor
        accessibilityTraits = on ? [.button, .selected] : [.button]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        symbol.frame = CGRect(x: 0, y: (bounds.height - 37) / 2, width: bounds.width, height: 21)
        name.frame = CGRect(x: 0, y: symbol.frame.maxY + 1, width: bounds.width, height: 16)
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
    var move: (Int) -> Void = { _ in }
    var jump: () -> Void = {}
    var strike: (Bool) -> Void = { _ in }
    var cooldownReady = true {
        didSet {
            if cooldownReady != oldValue { faces[.strike]?.showReady(cooldownReady) }
        }
    }
    private var faces: [Key: KeyFace] = [:]
    // Keep the most recently engaged direction last so a second thumb can override the first.
    private var held: [(touch: UITouch, key: Key)] = []
    private var accessibleDirection: Key?
    private var accessibleStrike = false
    private var currentStrike = false
    private var currentDirection = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isAccessibilityElement = false
        for key in Key.allCases {
            let face = KeyFace(key)
            face.pad = self
            face.showReady(cooldownReady)
            face.activate = { [weak self] in self?.accessibilityPress(key) }
            faces[key] = face
            addSubview(face)
        }
        accessibilityElements = Key.allCases.compactMap { faces[$0] }
    }

    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = min(76, max(44, (bounds.width - 24) / 5.5))
        let spacing: CGFloat = 8
        for key in Key.allCases {
            let x: CGFloat
            switch key {
            case .left: x = 0
            case .right: x = width + spacing
            case .jump: x = bounds.width - 2 * width - spacing
            case .strike: x = bounds.width - width
            }
            faces[key]?.frame = CGRect(x: x, y: 0, width: width, height: bounds.height)
        }
    }

    private func key(at touch: UITouch) -> Key? {
        let point = touch.location(in: self)
        return Key.allCases.first { faces[$0]?.frame.contains(point) == true }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard let key = key(at: touch) else { continue }
            held.append((touch, key))
            if key == .jump { jump() }
        }
        refresh()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let oldKey = held.first { $0.touch === touch }?.key
            let newKey = key(at: touch)
            guard oldKey != newKey else { continue }
            held.removeAll { $0.touch === touch }
            // Slide between directions. Jump and strike need a fresh press.
            if let newKey, newKey.direction != 0 { held.append((touch, newKey)) }
        }
        refresh()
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

    private func accessibilityPress(_ key: Key) {
        switch key {
        case .left, .right: accessibleDirection = accessibleDirection == key ? nil : key
        case .jump: jump()
        case .strike: accessibleStrike.toggle()
        }
        refresh()
    }

    private func refresh() {
        let direction = held.last { $0.key.direction != 0 }?.key.direction ?? accessibleDirection?.direction ?? 0
        if direction != currentDirection {
            currentDirection = direction
            move(direction)
        }
        let isStriking = held.contains { $0.key == .strike } || accessibleStrike
        if currentStrike != isStriking {
            currentStrike = isStriking
            strike(isStriking)
        }
        for (key, face) in faces {
            face.light(held.contains { $0.key == key } || accessibleDirection == key || (key == .strike && accessibleStrike))
        }
    }
}
