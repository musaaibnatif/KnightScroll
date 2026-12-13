import KnightScrollCore
import SwiftUI

/// A short path through the existing kingdom. Every spend needs an explicit
/// Build or Pick. Exploring the map and trying on locked items is always free.
@MainActor
struct SimpleTown: View {
    @ObservedObject var game: GameCoordinator
    let dismiss: () -> Void

    private enum Page {
        case town, practice, looks, offers, reward(Cosmetic), details(Quarter)
    }

    @State private var page: Page = .town
    @State private var site: Project?
    @State private var selected: Cosmetic?
    @State private var opening: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var realm: Kingdom { game.kingdom }
    private var focus: Project {
        site ?? Project.allCases.first(where: realm.canBuild) ?? .bridge
    }

    var body: some View {
        if case .details(let tab) = page {
            GreywatchView(game: game, dismiss: dismiss, tab: tab) { page = .town }
        } else {
            VStack(spacing: 8) {
                header
                GeometryReader { space in
                    ScrollView {
                        content
                            .frame(maxWidth: .infinity, minHeight: space.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(maxWidth: 850)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(MarchStyle.void.opacity(0.54).ignoresSafeArea())
            .font(MarchStyle.font(15))
            .foregroundStyle(MarchStyle.parchment)
            .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .town: town
        case .practice: practice
        case .looks: closet
        case .offers: offers
        case .reward(let item): reward(item)
        case .details: EmptyView()
        }
    }

    private func back() {
        switch page {
        case .town: dismiss()
        case .offers, .reward: page = .looks
        default: page = .town
        }
    }

    private var heading: String {
        switch page {
        case .town: "Town"
        case .looks: "Looks"
        case .offers: "Pick one"
        case .practice: "Practice"
        case .reward: "New look"
        case .details: ""
        }
    }

    private var header: some View {
        HStack {
            Button(action: back) { Image(systemName: "chevron.left") }
                .buttonStyle(MenuAction())
                .accessibilityLabel("Back")
                .accessibilityIdentifier("kingdom-back")
            Spacer()
            if case .town = page {
                Button { page = .details(.town) } label: { Image(systemName: "ellipsis") }
                    .buttonStyle(MenuAction())
                    .accessibilityLabel("Town details")
                    .accessibilityIdentifier("town-more")
            } else if case .looks = page, !realm.sealPreview.isEmpty {
                Button {
                    selected = realm.sealPreview.first
                    opening = realm.openings
                    page = .offers
                } label: {
                    Label("Surprise", systemImage: "gift.fill")
                }
                .buttonStyle(MenuAction(prominent: true))
                .accessibilityHint("Preview a choice of new looks for one seal.")
                .accessibilityIdentifier("open-seal")
            }
        }
        .overlay {
            HStack(spacing: 12) {
                Text(heading).font(MarchStyle.font(22, relativeTo: .title2))
                    .accessibilityAddTraits(.isHeader)
                if case .town = page, realm.crewRescued {
                    supply(realm.supplies).accessibilityIdentifier("kingdom-wallet")
                } else if case .looks = page, realm.seals > 0 {
                    Label("\(realm.seals)", systemImage: "seal.fill")
                        .accessibilityLabel("\(realm.seals) seals")
                        .accessibilityIdentifier("seal-balance")
                }
            }
            .foregroundStyle(MarchStyle.bright)
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 150)
            .allowsHitTesting(false)
        }
    }

    private func supply(_ amount: Int) -> some View {
        HStack(spacing: 5) {
            TownSprite(name: "chest_closed").frame(width: 32, height: 26)
            Text("\(amount)")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(amount == 1 ? "1 supply" : "\(amount) supplies")
    }

    // MARK: Town

    private var sites: [Project] {
        if realm.projects.isEmpty { return [.bridge, .ferry] }
        return Project.allCases.filter { $0 != .keep || realm.projects.count >= 4 }
    }

    private var town: some View {
        VStack(spacing: 14) {
            if realm.crewRescued {
                HStack(spacing: 10) {
                    if realm.projects.isEmpty { ResidentSprite(project: .bridge) }
                    ForEach(sites, id: \.self) { building($0) }
                    if realm.projects.isEmpty { ResidentSprite(project: .ferry) }
                }
            } else {
                VStack {
                    HStack(alignment: .bottom) {
                        ResidentSprite(project: .bridge)
                        TownSprite(name: "cart").frame(width: 78, height: 78)
                        ResidentSprite(project: .ferry)
                    }
                    Text("25m").font(MarchStyle.font(21))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Find the builders at 25 meters")
            }
            HStack(spacing: 10) {
                Button {
                    selected = nil
                    page = .looks
                } label: {
                    VStack(spacing: 3) {
                        KnightPreview(outfit: realm.equipped, rank: realm.moonsteelRank)
                            .scaleEffect(0.67).frame(width: 100, height: 66)
                        HStack(spacing: 4) {
                            Text("Looks")
                            if realm.seals > 0 { Image(systemName: "gift.fill") }
                        }
                    }
                }
                .buttonStyle(TownCard())
                .accessibilityLabel(realm.seals > 0 ? "Looks, gift ready" : "Looks")
                .accessibilityIdentifier("town-looks")
                Spacer(minLength: 0)
                if realm.crewRescued { buildAction(focus) }
                Button {
                    dismiss()
                    game.start()
                } label: {
                    Text("Play").font(MarchStyle.font(20)).frame(minWidth: 72, minHeight: 48)
                }
                .buttonStyle(MenuAction(prominent: !realm.canBuild(focus)))
                .accessibilityIdentifier("kingdom-march")
                Spacer(minLength: 0)
                Button { page = .practice } label: {
                    VStack(spacing: 3) {
                        CreaturePortrait(role: .hound)
                        Text("Practice")
                    }
                }
                .buttonStyle(TownCard())
                .accessibilityLabel("Practice")
                .accessibilityIdentifier("town-practice")
            }
            .lineLimit(1).minimumScaleFactor(0.65)
        }
        .frame(maxWidth: 700)
    }

    private func building(_ item: Project) -> some View {
        let done = realm.projects.contains(item)
        let focused = focus == item
        return Button {
            site = item
            if done && item == .forge { page = .details(.forge) }
            if done && item == .keep { page = .details(.route) }
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    ProjectIcon(project: item, built: done || focused, size: 70)
                    if done {
                        ResidentSprite(project: item).scaleEffect(0.66, anchor: .bottomTrailing)
                    }
                }
                .frame(height: 74)
                Text(item.title).lineLimit(1).minimumScaleFactor(0.65)
            }
            .frame(maxWidth: 110)
            .overlay(alignment: .topLeading) {
                if done { Image(systemName: "checkmark").foregroundStyle(MarchStyle.goodHealth) }
            }
        }
        .buttonStyle(TownCard(selected: focused))
        .accessibilityLabel(item.title)
        .accessibilityValue(done ? "Built" : "Costs \(item.cost) supplies")
        .accessibilityAddTraits(focused ? .isSelected : [])
        .accessibilityIdentifier("project-" + item.rawValue)
    }

    @ViewBuilder private func buildAction(_ item: Project) -> some View {
        if realm.projects.contains(item) {
            Label("Built", systemImage: "checkmark")
                .foregroundStyle(MarchStyle.goodHealth)
                .accessibilityIdentifier("built-" + item.rawValue)
        } else {
            Button {
                site = item
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { game.build(item) }
            } label: {
                HStack(spacing: 8) {
                    Text("Build").font(MarchStyle.font(19))
                    supply(item.cost)
                }
                .frame(minHeight: 48)
            }
            .buttonStyle(MenuAction(prominent: true))
            .disabled(!realm.canBuild(item))
            .accessibilityLabel("Build \(item.title) for \(item.cost) supplies")
            .accessibilityIdentifier("build-" + item.rawValue)
        }
    }

    private var practice: some View {
        HStack(spacing: 16) {
            ForEach(EnemyRole.bestiary, id: \.self) { role in
                Button {
                    dismiss()
                    game.practice(nil, against: role)
                } label: {
                    VStack(spacing: 8) {
                        CreaturePortrait(role: role).scaleEffect(1.3).frame(height: 92)
                        Text(role.title).lineLimit(1).minimumScaleFactor(0.65)
                    }
                    .frame(maxWidth: 170, minHeight: 132)
                }
                .buttonStyle(TownCard())
                .accessibilityLabel("Practice against " + role.title)
                .accessibilityIdentifier("drill-" + role.rawValue)
            }
        }
    }

    // MARK: Looks

    private var closet: some View {
        HStack(spacing: 16) {
            VStack(spacing: 6) {
                let outfit = selected.map { realm.equipped.previewing($0) } ?? realm.equipped
                KnightPreview(outfit: outfit, rank: realm.moonsteelRank)
                if let item = selected {
                    Text(item.title).foregroundStyle(MarchStyle.bright)
                    if realm.owned.contains(item) {
                        let equipped = realm.equipped[item.slot] == item
                        Button(equipped ? "Remove" : "Wear") {
                            if equipped { game.unequip(item.slot) } else { game.equip(item) }
                            selected = nil
                        }
                        .buttonStyle(MenuAction(prominent: !equipped))
                        .accessibilityIdentifier("equip-cosmetic")
                    } else if realm.seals > 0 && item != .moonsteel {
                        claimButton(item)
                    } else {
                        fireProgress
                    }
                } else if let set = outfit.matchedTheme {
                    Label(set.title + " set", systemImage: "sparkles")
                        .foregroundStyle(MarchStyle.bright)
                } else if realm.seals == 0 && !realm.remaining.isEmpty {
                    fireProgress
                }
            }
            .frame(width: 158)
            HStack(spacing: 6) {
                ForEach(CosmeticTheme.allCases, id: \.self) { theme in
                    VStack(spacing: 6) {
                        Text(theme.title)
                            .font(MarchStyle.font(12))
                            .foregroundStyle(MarchStyle.gilt)
                        ForEach(theme.pieces, id: \.self) { piece($0) }
                    }
                    .frame(maxWidth: 74)
                }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.62)
    }

    private var fireProgress: some View {
        let count = realm.fires % 3
        return HStack(spacing: 7) {
            ForEach(0..<3, id: \.self) { index in
                TownSprite(name: "torch").frame(width: 15, height: 40)
                    .saturation(index < count ? 1 : 0).opacity(index < count ? 1 : 0.48)
            }
            Image(systemName: "arrow.right")
            Image(systemName: "seal.fill").foregroundStyle(MarchStyle.bright)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) of 3 fires toward the next seal")
    }

    private func piece(_ item: Cosmetic) -> some View {
        let owned = realm.owned.contains(item)
        let equipped = realm.equipped[item.slot] == item
        return Button {
            selected = item
            opening = realm.openings
        } label: {
            EffectIcon(item: item)
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay(alignment: .topTrailing) {
                    if equipped || !owned {
                        Image(systemName: equipped ? "checkmark" : "lock.fill")
                            .font(.caption.bold())
                            .foregroundStyle(equipped ? MarchStyle.goodHealth : MarchStyle.parchment)
                    }
                }
        }
        .buttonStyle(TownCard(selected: selected == item))
        .accessibilityLabel(item.title + ", " + item.slot.title)
        .accessibilityValue(equipped ? "Wearing" : (owned ? "Owned" : "Locked"))
        .accessibilityAddTraits(selected == item ? .isSelected : [])
        .accessibilityIdentifier("preview-" + item.rawValue)
    }

    private var offers: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                ForEach(Array(realm.sealPreview.enumerated()), id: \.element) { index, item in
                    Button { selected = item } label: {
                        VStack(spacing: 5) {
                            KnightPreview(outfit: realm.equipped.previewing(item), rank: realm.moonsteelRank)
                            HStack(spacing: 3) {
                                EffectIcon(item: item)
                                Text(item.title).lineLimit(1).minimumScaleFactor(0.65)
                            }
                        }
                        .frame(maxWidth: 170)
                    }
                    .buttonStyle(TownCard(selected: selected == item))
                    .accessibilityLabel(item.title)
                    .accessibilityValue(item.slot.title)
                    .accessibilityAddTraits(selected == item ? .isSelected : [])
                    .accessibilityIdentifier("seal-choice-\(index)")
                }
            }
            if let selected { claimButton(selected) }
        }
    }

    private func claimButton(_ item: Cosmetic) -> some View {
        Button {
            guard opening == realm.openings, let reward = game.openSeal(choice: item) else { return }
            opening = nil
            game.equip(reward)
            selected = reward
            page = .reward(reward)
        } label: {
            HStack {
                Text("Pick")
                Image(systemName: "seal.fill")
                Text("1")
            }
            .frame(minWidth: 92, minHeight: 40)
        }
        .buttonStyle(MenuAction(prominent: true))
        .accessibilityLabel("Pick and wear " + item.title + " for one seal")
        .accessibilityIdentifier("claim-seal")
    }

    private func reward(_ item: Cosmetic) -> some View {
        VStack(spacing: 10) {
            KnightPreview(outfit: realm.equipped, rank: realm.moonsteelRank)
                .scaleEffect(1.28).frame(width: 195, height: 136)
            Text(item.title)
                .font(MarchStyle.font(21)).foregroundStyle(MarchStyle.bright)
                .accessibilityIdentifier("seal-reward")
            if let set = realm.equipped.matchedTheme {
                Label(set.title + " set", systemImage: "sparkles")
                    .foregroundStyle(MarchStyle.goodHealth)
            }
            Button("Done") { page = .town }
                .buttonStyle(MenuAction(prominent: true))
                .accessibilityIdentifier("seal-done")
        }
    }
}

private struct EffectIcon: View {
    let item: Cosmetic

    var body: some View {
        if let name = WardrobeArt.texture(item, frame: 3) {
            let crop: CGRect? = item.slot == .blade ? nil : CGRect(x: 96, y: 0, width: 32, height: 32)
            TownSprite(name: name, crop: crop, tint: WardrobeArt.tint(item))
                .frame(width: 38, height: 38)
        }
    }
}

private struct TownCard: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(6)
            .frame(minWidth: 44, minHeight: 44)
            .background(configuration.isPressed || selected ? MarchStyle.stone : MarchStyle.iron)
            .foregroundStyle(selected ? MarchStyle.bright : MarchStyle.parchment)
            .overlay {
                Rectangle().strokeBorder(selected ? MarchStyle.bright : MarchStyle.deep,
                                         lineWidth: selected ? 3 : 1)
            }
            .contentShape(Rectangle())
    }
}
