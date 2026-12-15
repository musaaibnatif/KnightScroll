import KnightScrollCore
import SwiftUI

/// A short path through the existing kingdom. Every spend needs an explicit
/// Build or Pick. Exploring the map and trying on locked items is always free.
@MainActor
struct SimpleTown: View {
    @ObservedObject var game: GameCoordinator
    let dismiss: () -> Void

    private enum Page {
        case town, practice, banners, looks, offers, reward(Cosmetic), details(Quarter)
    }

    @State private var page: Page = .town
    @State private var site: Project?
    @State private var selected: Cosmetic?
    @State private var browsing: CosmeticTheme?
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
            .background {
                TownBackdrop(kingdom: realm)
                    .overlay(MarchStyle.void.opacity(0.54).ignoresSafeArea())
            }
            .font(MarchStyle.font(15))
            .foregroundStyle(MarchStyle.parchment)
            .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .town: town
        case .practice: practice
        case .banners:
            BannerBoard(realm: realm, initialDistrict: game.selectedDistrict,
                        initialCharter: game.selectedCharter) { district, charter in
                game.selectedDistrict = district
                game.selectedCharter = charter
                dismiss()
                game.start()
            }
        case .looks: closet
        case .offers: offers
        case .reward(let item): reward(item)
        case .details: EmptyView()
        }
    }

    private func back() {
        switch page {
        case .town: dismiss()
        case .offers, .reward:
            selected = nil
            opening = nil
            page = .looks
        default: page = .town
        }
    }

    private var heading: String {
        switch page {
        case .town: "Town"
        case .looks: "Looks"
        case .offers: "Pick one"
        case .practice: "Practice"
        case .banners: "Banners"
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
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Text(heading).font(MarchStyle.font(22, relativeTo: .title2))
                    .accessibilityAddTraits(.isHeader)
                if case .town = page, realm.crewRescued {
                    supply(realm.supplies).accessibilityIdentifier("kingdom-wallet")
                } else if case .banners = page {
                    Text("\(realm.banners.count)/6")
                        .accessibilityLabel("\(realm.banners.count) of 6 banners")
                        .accessibilityIdentifier("banner-total")
                } else if case .looks = page, realm.seals > 0 {
                    Label("\(realm.seals)", systemImage: "seal.fill")
                        .accessibilityLabel(realm.seals == 1 ? "1 seal" : "\(realm.seals) seals")
                        .accessibilityIdentifier("seal-balance")
                }
            }
            .foregroundStyle(MarchStyle.bright)
            .lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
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
                .lineLimit(1).minimumScaleFactor(0.6)
                .buttonStyle(MenuAction(prominent: true))
                .accessibilityHint("Preview a choice of new looks for one seal.")
                .accessibilityIdentifier("open-seal")
            } else {
                Color.clear.frame(width: 44, height: 1)
            }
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
                    browsing = nil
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
        let route: Crossing? = item == .bridge ? .bridge : (item == .ferry ? .ferry : nil)
        return Button {
            site = item
            if done && item == .forge { page = .details(.forge) }
            if done && item == .keep { page = .banners }
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    ProjectIcon(project: item, built: done || focused, size: 70)
                    if done {
                        ResidentSprite(project: item).scaleEffect(0.66, anchor: .bottomTrailing)
                    }
                }
                .frame(height: 74)
                HStack(spacing: 3) {
                    Text(item.title).lineLimit(1).minimumScaleFactor(0.65)
                    if let route {
                        Image("Hud-" + route.bonus.rawValue).resizable().interpolation(.none)
                            .frame(width: 18, height: 18)
                    }
                }
            }
            .frame(maxWidth: 110)
            .overlay(alignment: .topLeading) {
                if done { Image(systemName: "checkmark").foregroundStyle(MarchStyle.goodHealth) }
            }
        }
        .buttonStyle(TownCard(selected: focused))
        .accessibilityLabel(item.title)
        .accessibilityValue(done ? "Built" : "Costs \(item.cost) supplies")
        .accessibilityHint(done && item == .keep ? "Choose a banner to earn." : route?.bonusHint ?? "")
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

    // Show one set at a time. The six swatches use the actual blade arcs.
    private var theme: CosmeticTheme {
        browsing ?? realm.equipped.blade?.theme ?? .frost
    }

    private var preview: Outfit {
        if let selected { return realm.equipped.previewing(selected) }
        return browsing?.outfit ?? realm.equipped
    }

    private var closet: some View {
        HStack(spacing: 14) {
            VStack(spacing: 4) {
                KnightPreview(outfit: preview, rank: realm.moonsteelRank, featured: selected)
                wardrobeAction
            }
            .frame(width: 164)
            VStack(spacing: 12) {
                HStack(spacing: 6) {
                    ForEach(CosmeticTheme.allCases, id: \.self) { style in
                        themeKey(style)
                    }
                }
                let count = theme.pieces.filter { realm.owned.contains($0) }.count
                HStack {
                    Text(theme.title).foregroundStyle(MarchStyle.bright)
                    Text("\(count)/3")
                    if count == 3 { Image(systemName: "sparkles") }
                }
                .font(MarchStyle.font(16))
                HStack(spacing: 9) {
                    ForEach(theme.pieces, id: \.self) { piece($0) }
                }
            }
            .frame(maxWidth: 395)
        }
        .lineLimit(1).minimumScaleFactor(0.62)
    }

    private func themeKey(_ style: CosmeticTheme) -> some View {
        Button {
            browsing = style
            selected = nil
        } label: {
            if let blade = style.outfit.blade {
                EffectIcon(item: blade)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .topTrailing) {
                        if realm.completed(style) {
                            Image(systemName: "checkmark").font(.caption.bold())
                        }
                    }
            }
        }
        .buttonStyle(TownCard(selected: theme == style))
        .accessibilityLabel(style.title + " set")
        .accessibilityValue(realm.completed(style) ? "Complete" : "Preview")
        .accessibilityAddTraits(theme == style ? .isSelected : [])
        .accessibilityIdentifier("set-" + style.rawValue)
    }

    @ViewBuilder private var wardrobeAction: some View {
        if let item = selected {
            Text(item.title).foregroundStyle(MarchStyle.bright)
            if realm.owned.contains(item) {
                let equipped = realm.equipped[item.slot] == item
                Button(equipped ? "Remove" : "Wear") {
                    if equipped { game.unequip(item.slot) } else { game.equip(item) }
                    selected = nil
                    browsing = nil
                }
                .buttonStyle(MenuAction(prominent: !equipped))
                .accessibilityIdentifier("equip-cosmetic")
            } else if item == .moonsteel {
                HStack {
                    TownSprite(name: "torch").frame(width: 14, height: 42)
                    Text("120m")
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Light your first fire at 120 meters")
            } else if realm.seals > 0 {
                claimButton(item)
            } else {
                sealProgress
            }
        } else if realm.completed(theme) {
            if realm.equipped.matchedTheme == theme {
                Label("Wearing", systemImage: "sparkles").foregroundStyle(MarchStyle.goodHealth)
                    .accessibilityIdentifier("set-worn")
            } else {
                Button("Wear set") { game.wearSet(theme) }
                    .buttonStyle(MenuAction(prominent: true))
                    .accessibilityIdentifier("wear-set")
            }
        } else if realm.seals == 0 {
            sealProgress
        }
    }

    private var sealProgress: some View {
        let fires = realm.fires % 3
        let stars = realm.stars % Kingdom.starsPerSeal
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Label("\(fires)/3", systemImage: "flame.fill")
                Label("\(stars)/\(Kingdom.starsPerSeal)", systemImage: "star.fill")
            }
            Image(systemName: "arrow.right")
            Image(systemName: "seal.fill").foregroundStyle(MarchStyle.bright)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(fires) of 3 fires or \(stars) of \(Kingdom.starsPerSeal) stars toward the next seal")
        .accessibilityIdentifier("seal-progress")
    }

    private func piece(_ item: Cosmetic) -> some View {
        let owned = realm.owned.contains(item)
        let equipped = realm.equipped[item.slot] == item
        return Button {
            selected = item
            opening = realm.openings
        } label: {
            VStack(spacing: 2) {
                EffectIcon(item: item)
                Text(item.slot.title).font(MarchStyle.font(12))
            }
                .frame(maxWidth: .infinity, minHeight: 54)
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
                            KnightPreview(outfit: realm.equipped.previewing(item), rank: realm.moonsteelRank,
                                          featured: item, still: true)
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
            guard opening == realm.openings, let reward = game.openSeal(choice: item, wear: true) else { return }
            opening = nil
            browsing = reward.theme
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
            KnightPreview(outfit: realm.equipped, rank: realm.moonsteelRank, featured: item)
                .scaleEffect(1.28).frame(width: 195, height: 136)
            Text(item.title)
                .font(MarchStyle.font(21)).foregroundStyle(MarchStyle.bright)
                .accessibilityIdentifier("seal-reward")
            HStack(spacing: 12) {
                if realm.completed(item.theme) {
                    if realm.equipped.matchedTheme == item.theme {
                        Label(item.theme.title, systemImage: "sparkles")
                            .foregroundStyle(MarchStyle.goodHealth)
                    } else {
                        Button("Wear set") { game.wearSet(item.theme) }
                            .buttonStyle(MenuAction()).accessibilityIdentifier("wear-set")
                    }
                }
                Button("Done") { page = .town }
                    .buttonStyle(MenuAction(prominent: true))
                    .accessibilityIdentifier("seal-done")
            }
        }
    }
}

/// Keep the six goals and their rewards together. Tapping a banner previews
/// it here. Leaving without pressing Play keeps the current route intact.
private struct BannerBoard: View {
    let realm: Kingdom
    let initialDistrict: District
    let initialCharter: Charter?
    let play: (District, Charter?) -> Void
    @State private var preview: Banner?

    private var selected: Banner {
        if let preview { return preview }
        if let initialCharter { return Banner(district: initialDistrict, charter: initialCharter) }
        for district in realm.availableDistricts {
            for charter in Charter.allCases {
                let banner = Banner(district: district, charter: charter)
                if !realm.banners.contains(banner) { return banner }
            }
        }
        return realm.latestBanner ?? Banner(district: initialDistrict, charter: .highRoad)
    }

    var body: some View {
        VStack(spacing: 12) {
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    Color.clear.frame(width: 1, height: 1)
                    ForEach(District.allCases, id: \.self) { district in
                        Text(district.title).foregroundStyle(MarchStyle.bright)
                    }
                }
                ForEach(Charter.allCases, id: \.self) { charter in
                    GridRow {
                        VStack(spacing: 3) {
                            ProjectIcon(project: charter == .highRoad ? .bridge : .ferry, built: true, size: 33)
                            Text(charter.title)
                        }
                        ForEach(District.allCases, id: \.self) { district in
                            flag(Banner(district: district, charter: charter))
                        }
                    }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.65)
            HStack(spacing: 12) {
                Text(selected.charter == .highRoad
                     ? "Beat the bridge guard and captain. Reach 480m."
                     : "Clear both ferries. Reach 480m.")
                    .accessibilityIdentifier("banner-goal")
                if realm.bestDistance(for: selected) > 0 {
                    Label("\(realm.bestDistance(for: selected))m", systemImage: "crown.fill")
                        .foregroundStyle(MarchStyle.bright)
                }
            }
            .lineLimit(2).minimumScaleFactor(0.7)
            HStack(spacing: 14) {
                Button("Free run") { play(selected.district, nil) }
                    .buttonStyle(MenuAction()).accessibilityIdentifier("banner-free")
                    .accessibilityHint("Start in \(selected.district.title) without a banner goal.")
                Button { play(selected.district, selected.charter) } label: {
                    Label("Play", systemImage: "play.fill")
                        .font(MarchStyle.font(20)).frame(minWidth: 104, minHeight: 44)
                }
                .buttonStyle(MenuAction(prominent: true))
                .accessibilityIdentifier("banner-play")
                .accessibilityHint("Start \(selected.charter.title) in \(selected.district.title).")
            }
        }
        .frame(maxWidth: 620)
    }

    private func flag(_ banner: Banner) -> some View {
        let open = realm.availableDistricts.contains(banner.district)
        let earned = realm.banners.contains(banner)
        let active = banner == selected
        return Button { preview = banner } label: {
            HStack(spacing: 4) {
                CharterBanner(banner: banner, width: 68)
                    .saturation(earned || active ? 1 : 0)
                    .opacity(earned || active ? 1 : 0.6)
                if earned {
                    Image(systemName: "checkmark").foregroundStyle(MarchStyle.goodHealth)
                } else if !open {
                    Image(systemName: "lock.fill")
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(TownCard(selected: active))
        .disabled(!open)
        .accessibilityLabel(banner.district.title + ", " + banner.charter.title)
        .accessibilityValue(earned ? "Won" : open ? "Available" : "Light all three fires there to unlock")
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("banner-" + banner.district.rawValue + "-" + banner.charter.rawValue)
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
