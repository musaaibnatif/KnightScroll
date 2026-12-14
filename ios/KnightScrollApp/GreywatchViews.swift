import KnightScrollCore
import SwiftUI

private struct GateKey: ButtonStyle {
    var lit = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(MarchStyle.font(13, relativeTo: .headline))
            .foregroundStyle(lit ? MarchStyle.bright : MarchStyle.parchment)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .frame(minWidth: 44, minHeight: 44)
            .background(configuration.isPressed ? MarchStyle.deep : (lit ? MarchStyle.stone : MarchStyle.iron))
            .overlay { Rectangle().strokeBorder(lit ? MarchStyle.gilt : MarchStyle.deep) }
            .overlay(alignment: .top) {
                Rectangle().fill(lit ? MarchStyle.bright : MarchStyle.gilt)
                    .frame(height: 1).padding(.horizontal, 2).padding(.top, 1)
            }
            .opacity(enabled ? 1 : 0.65)
            .contentShape(Rectangle())
    }
}

private extension View {
    func gatePlate() -> some View {
        padding(.horizontal, 16).padding(.vertical, 13)
            .frame(maxWidth: .infinity)
            .background { MarchPanel() }
    }

    func gateNote() -> some View {
        font(MarchStyle.font(12, relativeTo: .subheadline))
            .foregroundStyle(MarchStyle.dim)
            .fixedSize(horizontal: false, vertical: true)
    }
}

enum Quarter: String, CaseIterable {
    case town, route, armory, forge, bestiary
}

@MainActor
struct GreywatchView: View {
    @ObservedObject var game: GameCoordinator
    let dismiss: () -> Void
    @State private var tab: Quarter
    private let back: () -> Void

    init(game: GameCoordinator, dismiss: @escaping () -> Void,
         tab: Quarter = .town, back: (() -> Void)? = nil) {
        self.game = game
        self.dismiss = dismiss
        self.back = back ?? dismiss
        _tab = State(initialValue: tab)
    }

    private var wallet: String {
        let supplies = game.kingdom.supplies
        let seals = game.kingdom.seals
        let stock = supplies == 1 ? "1 supply" : "\(supplies) supplies"
        return stock + "  /  " + (seals == 1 ? "1 seal" : "\(seals) seals")
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button("Back", action: back)
                    .buttonStyle(GateKey())
                    .accessibilityIdentifier("kingdom-back")
                Spacer(minLength: 0)
                VStack(spacing: 3) {
                    Text("GREYWATCH")
                        .font(MarchStyle.font(19, relativeTo: .title2))
                        .foregroundStyle(MarchStyle.bright)
                        .accessibilityAddTraits(.isHeader)
                    Text(wallet)
                        .font(MarchStyle.font(12, relativeTo: .caption)).foregroundStyle(MarchStyle.gilt)
                        .accessibilityIdentifier("kingdom-wallet")
                }
                .lineLimit(1).minimumScaleFactor(0.65)
                Spacer(minLength: 0)
                Button("March") { dismiss(); game.start() }
                    .buttonStyle(GateKey(lit: true))
                    .accessibilityIdentifier("kingdom-march")
            }
            HStack(spacing: 5) {
                ForEach(Quarter.allCases, id: \.self) { quarter in
                    Button { tab = quarter } label: {
                        Text(quarter.rawValue.capitalized)
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GateKey(lit: tab == quarter))
                    .accessibilityAddTraits(tab == quarter ? .isSelected : [])
                    .accessibilityIdentifier("kingdom-tab-" + quarter.rawValue)
                }
            }
            ScrollView {
                switch tab {
                case .town:
                    TownLedger(game: game) { tab = $0 }
                case .route:
                    RoadOrders(game: game)
                case .armory:
                    ArmoryView(game: game)
                case .forge:
                    ForgeView(game: game, dismiss: dismiss)
                case .bestiary:
                    BestiaryView(game: game, dismiss: dismiss)
                }
            }
            .id(tab)
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: 820)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            TownBackdrop(kingdom: game.kingdom)
                .overlay(MarchStyle.void.opacity(0.72).ignoresSafeArea())
        }
        .font(MarchStyle.font(13))
        .multilineTextAlignment(.center)
        .foregroundStyle(MarchStyle.parchment)
    }
}

private extension Project {
    var purpose: String {
        switch self {
        case .bridge: "Take the bridge above the patrol for Speed."
        case .ferry: "Clear the ferry deck to earn a Shield."
        case .market: "Carry a parcel from either crossing to fire two. The next guarded chest restores 15 Vitality."
        case .forge: "Practice in the yard and reserve a technique for the first fire."
        case .keep: "Lead a convoy on the High Road or defend two ferries in River Guard."
        }
    }

    func dispatch(_ realm: Kingdom) -> String {
        switch self {
        case .bridge:
            return realm.jobs.contains(.bridge)
                ? "My apprentice marked a second landing. Watch for the sentry up high."
                : "Cross without falling and I’ll mark another landing."
        case .ferry:
            if realm.ferryMissed { return "I got the families home. The cargo’s still out there." }
            return realm.jobs.contains(.ferry)
                ? "The cargo is safe. My second boat is waiting farther downriver."
                : "Clear the deck and I can launch the second boat."
        case .market:
            if realm.parcelDelivered { return "The traders are back. Take another parcel on your way out." }
            if realm.jobs.contains(.ferry) { return "Ivo’s cargo arrived. I’ve packed a parcel for the next fire." }
            return "I’ll send a trader once your parcel reaches the second fire."
        case .forge:
            if realm.captain == .lost { return "Let’s practice the captain’s attacks in the yard." }
            return "Try your swing here. Nothing in the yard costs a supply."
        case .keep:
            if let banner = realm.latestBanner {
                return "\(banner.charter.title) flies over \(banner.district.title). Best march \(realm.bestDistance(for: banner)) m."
            }
            return "Every district has two banners to win. Choose a charter at the gate."
        }
    }
}

@MainActor
private struct TownLedger: View {
    @ObservedObject var game: GameCoordinator
    let visit: (Quarter) -> Void
    @State private var selection: Project?
    private var realm: Kingdom { game.kingdom }
    private var project: Project {
        selection ?? Project.allCases.first(where: realm.canBuild) ?? .bridge
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                ForEach(Project.allCases, id: \.self) { item in
                    let built = realm.projects.contains(item)
                    Button { selection = item } label: {
                        VStack(spacing: 4) {
                            ProjectIcon(project: item, built: built, size: 39)
                            Text(item.title)
                            Text(built ? item.resident : "Cost \(item.cost)")
                                .font(MarchStyle.font(11, relativeTo: .caption))
                                .foregroundStyle(built ? MarchStyle.goodHealth : MarchStyle.dim)
                        }
                        .lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GateKey(lit: item == project))
                    .accessibilityLabel(item.title)
                    .accessibilityValue(built ? "Built, \(item.resident)" : "Costs \(item.cost) supplies")
                    .accessibilityAddTraits(item == project ? .isSelected : [])
                    .accessibilityIdentifier("project-" + item.rawValue)
                }
            }
            HStack(spacing: 12) {
                ResidentSprite(project: project)
                VStack(alignment: .leading, spacing: 5) {
                    Text(project.resident + "  /  " + project.title)
                        .font(MarchStyle.font(15, relativeTo: .headline))
                        .foregroundStyle(MarchStyle.bright)
                    Text(project.purpose).fixedSize(horizontal: false, vertical: true)
                    if realm.projects.contains(project) {
                        Text(project.dispatch(realm)).gateNote()
                    } else if let requirement {
                        Text(requirement).gateNote()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
                if realm.canBuild(project) {
                    Button("Build / \(project.cost)") {
                        let chosen = project
                        selection = chosen
                        game.build(chosen)
                    }
                    .buttonStyle(GateKey(lit: true))
                    .accessibilityLabel("Build \(project.title) for \(project.cost) supplies")
                    .accessibilityIdentifier("build-" + project.rawValue)
                } else if realm.projects.contains(project), project == .forge || project == .keep {
                    Button(project == .forge ? "Yard" : "Charters") {
                        visit(project == .forge ? .forge : .route)
                    }
                    .buttonStyle(GateKey(lit: true))
                }
            }
            .gatePlate()
            Text(townGoal).gateNote()
            if project == .keep, realm.projects.contains(.keep) {
                bannerHall
            }
        }
    }

    private var bannerHall: some View {
        VStack(spacing: 7) {
            ForEach(District.allCases, id: \.self) { district in
                HStack(spacing: 6) {
                    Text(district.title).foregroundStyle(MarchStyle.gilt)
                        .frame(width: 94, alignment: .leading)
                    ForEach(Charter.allCases, id: \.self) { order in
                        let banner = Banner(district: district, charter: order)
                        let earned = realm.banners.contains(banner)
                        let open = realm.availableDistricts.contains(district)
                        let best = realm.bestDistance(for: banner)
                        Button {
                            game.selectedDistrict = district
                            game.selectedCharter = order
                            visit(.route)
                        } label: {
                            HStack(spacing: 6) {
                                CharterBanner(banner: banner)
                                    .saturation(earned ? 1 : 0).opacity(earned ? 1 : 0.45)
                                VStack(spacing: 3) {
                                    Text(order.title)
                                    Text(open ? "Best \(best) m" : "Locked").gateNote()
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GateKey(lit: earned))
                        .disabled(!open)
                        .accessibilityLabel(district.title + ", " + order.title)
                        .accessibilityValue((earned ? "Banner won" : "Unclaimed") + ", best \(best) meters")
                        .accessibilityIdentifier("banner-" + district.rawValue + "-" + order.rawValue)
                    }
                }
            }
        }
        .gatePlate()
    }

    private var requirement: String? {
        if !realm.crewRescued { return "Rescue Mara and Ivo at the cart, 25 m from the gate." }
        if project == .keep && realm.projects.count < 4 { return "Finish the other four projects first." }
        if realm.projects.isEmpty && project != .bridge && project != .ferry {
            return "Restore the bridge or ferry first."
        }
        let shortfall = project.cost - realm.supplies
        guard shortfall > 0 else { return nil }
        return shortfall == 1 ? "One more supply needed." : "\(shortfall) more supplies needed."
    }

    private var townGoal: String {
        if realm.projects.count == Project.allCases.count {
            return "Greywatch restored  /  \(realm.banners.count) of 6 banners"
        }
        if !realm.jobs.contains(.street) && !realm.projects.isEmpty {
            return "Street job  /  Hit both street guards with one swing for an extra supply."
        }
        if realm.projects.isEmpty { return "Restore the bridge for Speed or the ferry for a Shield. You can build both." }
        return "Bank a supply at the crossing and another at each fire after the first."
    }
}

@MainActor
private struct RoadOrders: View {
    @ObservedObject var game: GameCoordinator
    private var realm: Kingdom { game.kingdom }

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                ForEach(District.allCases, id: \.self) { district in
                    let open = realm.availableDistricts.contains(district)
                    Button { game.selectedDistrict = district } label: {
                        VStack(spacing: 4) {
                            Text(district.title)
                            Text(realm.restored.contains(district) ? "Restored" : (open ? "Open" : "Locked"))
                                .font(MarchStyle.font(11, relativeTo: .caption)).foregroundStyle(MarchStyle.dim)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GateKey(lit: game.selectedDistrict == district))
                    .disabled(!open)
                    .accessibilityAddTraits(game.selectedDistrict == district ? .isSelected : [])
                    .accessibilityIdentifier("district-" + district.rawValue)
                }
            }
            Text(districtBrief).gateNote()

            if realm.projects.contains(.keep) {
                HStack(spacing: 6) {
                    charterKey(nil)
                    ForEach(Charter.allCases, id: \.self) { charter in charterKey(charter) }
                }
                VStack(spacing: 6) {
                    Text(charterBrief).fixedSize(horizontal: false, vertical: true)
                    if let order = game.selectedCharter {
                        let key = Banner(district: game.selectedDistrict, charter: order)
                        Text("Best \(realm.bestDistance(for: key)) m  /  \(realm.banners.count) of 6 banners")
                            .foregroundStyle(MarchStyle.gilt)
                    }
                }
                .gatePlate()
            } else {
                Text("Restore the Keep to lead a convoy and win banners.").gateNote()
            }
            if !realm.restored.isSuperset(of: District.allCases) {
                Text("Light three fires in one district on the same march to restore it as a starting point.").gateNote()
            }
        }
    }

    private func charterKey(_ order: Charter?) -> some View {
        let selected = order == game.selectedCharter
        return Button { game.selectedCharter = order } label: {
            VStack(spacing: 4) {
                Text(order?.title ?? "Free march")
                if let order {
                    let banner = Banner(district: game.selectedDistrict, charter: order)
                    let earned = realm.banners.contains(banner)
                    HStack(spacing: 4) {
                        if earned { CharterBanner(banner: banner) }
                        Text(earned ? "Banner won" : "Unclaimed")
                            .font(MarchStyle.font(11, relativeTo: .caption))
                            .foregroundStyle(earned ? MarchStyle.goodHealth : MarchStyle.dim)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(GateKey(lit: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("charter-" + (order?.rawValue ?? "free"))
    }

    private var districtBrief: String {
        let restored = realm.restored.contains(game.selectedDistrict)
        switch game.selectedDistrict {
        case .wall:
            return restored ? "Clear the sentry for the courier’s high path." : "Jump between ledges and strike from above."
        case .gatehouse:
            return restored ? "Counter the rusher to open a second exit." : "Draw the sentry out of the doorway, then counter."
        case .crypt:
            return restored ? "Break the rear guard or circle back to reach the vault." : "Low ceilings favor cleaving a pair in one swing."
        }
    }

    private var charterBrief: String {
        switch game.selectedCharter {
        case .highRoad: "Take the bridge. Defeat its sentry and the captain, then light the third fire."
        case .riverGuard: "Board both ferries. Clear each deck before docking and light the third fire."
        case nil: "Choose any path. Each district opens onto the next."
        }
    }
}

private extension Technique {
    var rule: String {
        switch self {
        case .falcon: "Strike a guard as you fall to break its stance and bounce."
        case .ironOath: "Counter a missed swing to halve the next hit."
        case .reaper: "Hit two foes at once to heal 5 Vitality once per group."
        }
    }

    func synergy(with other: Technique) -> String {
        switch (self, other) {
        case (.falcon, .ironOath), (.ironOath, .falcon):
            return "A counter primes a bounce on your next falling hit."
        case (.falcon, .reaper), (.reaper, .falcon):
            return "Cleave on the way down to earn a midair jump."
        case (.ironOath, .reaper), (.reaper, .ironOath):
            return "Catch two with a counter to block a full hit once per group."
        default: return rule
        }
    }
}

@MainActor
private struct ForgeView: View {
    @ObservedObject var game: GameCoordinator
    let dismiss: () -> Void

    var body: some View {
        if !game.kingdom.projects.contains(.forge) {
            VStack(spacing: 8) {
                ProjectIcon(project: .forge, built: false, size: 56)
                Text("Build the Forge for 3 supplies to open Orren’s practice yard.")
                Text("All three techniques can appear at watchfires without the Forge.").gateNote()
            }
            .gatePlate()
        } else {
            VStack(spacing: 8) {
                ForEach(Technique.allCases, id: \.self) { skill in
                    let chosen = game.reservedTechnique == skill
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(skill.title).foregroundStyle(MarchStyle.bright)
                            Text(skill.rule).gateNote()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                        Button("Practice") { dismiss(); game.practice(skill) }
                            .buttonStyle(GateKey())
                            .accessibilityLabel("Practice " + skill.title)
                            .accessibilityIdentifier("practice-" + skill.rawValue)
                        Button(chosen ? "Reserved" : "Reserve") {
                            game.reservedTechnique = chosen ? nil : skill
                        }
                        .buttonStyle(GateKey(lit: chosen))
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                        .accessibilityLabel((chosen ? "Clear reservation for " : "Reserve ") + skill.title)
                        .accessibilityIdentifier("reserve-" + skill.rawValue)
                    }
                    .gatePlate()
                }
                Text("Reserve one offer at the first fire. Practice gives no rewards and leaves records untouched.").gateNote()
                if game.kingdom.captain != .unknown {
                    Button("Practice against the captain") { dismiss(); game.practice(nil) }
                        .buttonStyle(GateKey())
                        .accessibilityIdentifier("practice-captain")
                }
            }
        }
    }
}

@MainActor
private struct ArmoryView: View {
    @ObservedObject var game: GameCoordinator
    @State private var selected: Cosmetic?
    @State private var revealed: Cosmetic?
    @State private var showEquipped = true
    private var realm: Kingdom { game.kingdom }
    private var preview: Cosmetic {
        revealed ?? selected ?? realm.equipped.blade ?? .moonsteel
    }
    private var outfit: Outfit {
        if showEquipped && realm.owned.contains(preview) { return realm.equipped }
        return Outfit(blade: preview.slot == .blade ? preview : realm.equipped.blade,
                      mantle: preview.slot == .mantle ? preview : realm.equipped.mantle,
                      steps: preview.slot == .steps ? preview : realm.equipped.steps)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 3) {
                    KnightPreview(outfit: outfit, rank: realm.moonsteelRank, featured: preview)
                    Text(preview.title).foregroundStyle(MarchStyle.bright)
                    Text(preview.slot.title).gateNote()
                    if realm.owned.contains(preview) {
                        let wearing = realm.equipped[preview.slot] == preview
                        Button(wearing ? "Remove" : "Equip") {
                            if wearing {
                                game.unequip(preview.slot)
                            } else {
                                game.equip(preview)
                            }
                            selected = preview
                            revealed = nil
                            showEquipped = true
                        }
                        .buttonStyle(GateKey(lit: !wearing))
                        .accessibilityLabel((wearing ? "Remove " : "Equip ") + preview.title)
                        .accessibilityIdentifier("equip-cosmetic")
                    } else {
                        Text("Preview only").gateNote()
                    }
                }
                .frame(width: 152)

                VStack(spacing: 7) {
                    if let reward = revealed {
                        Text("Unlocked  /  " + reward.title)
                            .foregroundStyle(MarchStyle.bright)
                            .accessibilityIdentifier("seal-reward")
                        Text("Equip the new \(reward.slot.title.lowercased()) effect or keep your current look.").gateNote()
                        Button("Keep current") {
                            selected = nil
                            revealed = nil
                            showEquipped = true
                        }
                            .buttonStyle(GateKey())
                            .accessibilityIdentifier("keep-cosmetic")
                    } else {
                        Text("Forge Seals  /  \(realm.seals)").foregroundStyle(MarchStyle.bright)
                        if realm.remaining.isEmpty {
                            Text("All effects collected.").gateNote()
                        } else {
                            Text(sealHint).gateNote()
                            if realm.seals > 0 {
                                Button(openTitle) {
                                    if let item = game.openSeal(choice: game.freePick ? preview : nil) {
                                        revealed = item
                                        selected = item
                                        showEquipped = false
                                    }
                                }
                                .buttonStyle(GateKey(lit: true))
                                .disabled(game.freePick && !realm.remaining.contains(preview))
                                .accessibilityIdentifier("open-seal")
                            }
                            Text("Remaining  /  " + realm.remaining.map(\.title).joined(separator: ", ")).gateNote()
                        }
                    }
                    Text(mastery).gateNote()
                }
                .frame(maxWidth: .infinity)
                .gatePlate()
            }
            if revealed == nil {
                ForEach(CosmeticSlot.allCases, id: \.self) { slot in
                    HStack(spacing: 6) {
                        Text(slot.title)
                            .frame(width: 68, alignment: .leading)
                            .foregroundStyle(MarchStyle.gilt)
                        ForEach(Cosmetic.allCases.filter { $0.slot == slot }, id: \.self) { item in
                            piece(item)
                        }
                    }
                }
            }
        }
    }

    private func piece(_ item: Cosmetic) -> some View {
        let owned = realm.owned.contains(item)
        let worn = realm.equipped[item.slot] == item
        let status = worn ? "Equipped" : (owned ? "Owned" : "Locked")
        return Button {
            selected = item
            showEquipped = false
        } label: {
            VStack(spacing: 3) {
                Text(item.title)
                Text(status).font(MarchStyle.font(11, relativeTo: .caption))
                    .foregroundStyle(worn ? MarchStyle.goodHealth : MarchStyle.dim)
            }
            .frame(maxWidth: .infinity).lineLimit(1).minimumScaleFactor(0.65)
        }
        .buttonStyle(GateKey(lit: item == preview))
        .accessibilityLabel(item.title + ", " + status)
        .accessibilityAddTraits(item == preview ? .isSelected : [])
        .accessibilityIdentifier("preview-" + item.rawValue)
    }

    private var openTitle: String {
        if !game.freePick { return "Open seal" }
        return realm.remaining.contains(preview) ? "Choose " + preview.title : "Select a locked effect"
    }

    private var sealHint: String {
        let waiting = realm.seals == 0
            ? "\(realm.fires % 3)/3 fires or \(realm.stars % Kingdom.starsPerSeal)/\(Kingdom.starsPerSeal) stars for a seal. "
            : ""
        if game.freePick { return waiting + "Choose any remaining effect below." }
        let next = realm.openings < 2 ? " Pick on opening 3." : (realm.openings < 5 ? " Pick on opening 6." : "")
        return waiting + "Each remaining effect has a 1 in \(realm.remaining.count) chance." + next
    }

    private var mastery: String {
        switch realm.moonsteelRank {
        case 0: "Light your first watchfire for the blue Moonsteel swing."
        case 1: "Moonsteel  /  \(realm.guardBreaks)/3 falling guard breaks with it equipped to add a spark."
        case 2: "Moonsteel  /  Defeat a captain with it equipped to earn the echo."
        default: "Moonsteel mastered  /  Spark and finishing echo"
        }
    }
}

@MainActor
struct WatchfireView: View {
    @ObservedObject var game: GameCoordinator
    @State private var pending: Technique?

    var body: some View {
        GeometryReader { geometry in
            if let offer = game.fire {
                ScrollView {
                    VStack(spacing: 9) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("WATCHFIRE  \(offer.index)")
                                    .font(MarchStyle.font(20, relativeTo: .title2))
                                    .foregroundStyle(MarchStyle.bright)
                                    .accessibilityAddTraits(.isHeader)
                                Text(offer.district.title + (offer.index.isMultiple(of: 3) ? " secured" : "") + "  /  \(game.run.health) Vitality")
                                    .gateNote()
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Button("Continue") { game.chooseFire(nil) }
                                .buttonStyle(GateKey())
                                .accessibilityHint("Leave the fire without changing techniques or healing.")
                                .accessibilityIdentifier("fire-skip")
                        }
                        if game.newMoonsteel {
                            let equipped = game.kingdom.equipped.blade == .moonsteel
                            let message = game.showEffects ? "Your next swing glows blue." : "Effects are off in Settings."
                            Text(equipped ? "Moonsteel equipped  /  " + message : "Moonsteel unlocked in the Armory.")
                                .foregroundStyle(MarchStyle.bright)
                                .accessibilityIdentifier("moonsteel-unlocked")
                        }
                        if let reward = game.fireReward {
                            Text(reward).foregroundStyle(MarchStyle.bright).accessibilityIdentifier("fire-reward")
                        }
                        if let pending, offer.held.count == 2 {
                            replace(pending, offer: offer)
                        } else {
                            options(offer)
                        }
                    }
                    .gatePlate()
                    .frame(maxWidth: 740)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .background(MarchStyle.void.opacity(0.72).ignoresSafeArea())
        .font(MarchStyle.font(13))
        .foregroundStyle(MarchStyle.parchment)
        .multilineTextAlignment(.center)
    }

    @ViewBuilder private func options(_ offer: FireOffer) -> some View {
        if !offer.held.isEmpty {
            Text("Held  /  " + offer.held.map(\.title).joined(separator: " + ")).gateNote()
        }
        HStack(alignment: .top, spacing: 8) {
            ForEach(offer.techniques, id: \.self) { skill in
                Button {
                    if offer.held.count == 2 { pending = skill } else { game.chooseFire(skill) }
                } label: {
                    VStack(spacing: 6) {
                        Text(skill.title)
                        Text(skill.rule).gateNote()
                        if offer.held.count == 1, let current = offer.held.first {
                            Text(skill.synergy(with: current)).gateNote()
                        }
                        if offer.held.count == 2 { Text("Preview swap").foregroundStyle(MarchStyle.bright) }
                    }
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(GateKey(lit: true))
                .accessibilityIdentifier("fire-" + skill.rawValue)
            }
        }
        HStack {
            if offer.recover {
                Button("Recover \(min(25, 100 - game.run.health)) Vitality") { game.chooseFire(nil, heal: true) }
                    .buttonStyle(GateKey())
                    .accessibilityIdentifier("fire-heal")
            }
            if offer.captainShield {
                Button("Captain’s Shield  /  10s") { game.chooseFire(nil, shield: true) }
                    .buttonStyle(GateKey())
                    .accessibilityIdentifier("fire-shield")
            }
        }
    }

    @ViewBuilder private func replace(_ incoming: Technique, offer: FireOffer) -> some View {
        Text("Make room for " + incoming.title).foregroundStyle(MarchStyle.gilt)
        HStack(alignment: .top, spacing: 8) {
            ForEach(offer.held, id: \.self) { old in
                if let kept = offer.held.first(where: { $0 != old }) {
                    Button { game.chooseFire(incoming, replacing: old) } label: {
                        VStack(spacing: 6) {
                            Text("Replace " + old.title)
                            Text(incoming.title + " + " + kept.title).gateNote()
                            Text(incoming.synergy(with: kept)).gateNote()
                        }
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GateKey(lit: true))
                    .accessibilityIdentifier("fire-replace-" + old.rawValue)
                }
            }
        }
        Button("Back") { pending = nil }
            .buttonStyle(GateKey())
            .accessibilityIdentifier("fire-back")
    }
}

@MainActor
private struct BestiaryView: View {
    @ObservedObject var game: GameCoordinator
    let dismiss: () -> Void
    @State private var chosen = EnemyRole.hound

    private var lesson: String {
        switch chosen {
        case .hound: "Jump as the hound leaps. Strike when it lands."
        case .skull: "Run under the dive. Turn and hit the skull while it hovers near the ground."
        case .mage: "Face the fireball. Strike just before it reaches you to send it back, or jump over it."
        default: chosen.advice
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(EnemyRole.bestiary, id: \.self) { role in
                    Button {
                        chosen = role
                    } label: {
                        VStack(spacing: 3) {
                            CreaturePortrait(role: role)
                            Text(role.title).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GateKey(lit: role == chosen))
                    .accessibilityAddTraits(role == chosen ? .isSelected : [])
                    .accessibilityIdentifier("foe-" + role.rawValue)
                }
            }
            HStack(spacing: 12) {
                Text(lesson).foregroundStyle(MarchStyle.parchment)
                    .font(MarchStyle.font(13, relativeTo: .body))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Practice") {
                    dismiss()
                    game.practice(nil, against: chosen)
                }
                .buttonStyle(GateKey(lit: true))
                .accessibilityLabel("Practice against " + chosen.title)
                .accessibilityIdentifier("drill-" + chosen.rawValue)
            }
            .gatePlate()
            Text("Practice is open from the start. Your records and supplies stay the same.").gateNote()
        }
    }
}
