import AppKit
import SwiftUI
import KiciCore

/// Menu bar extra: SF Symbol "cat" (template). Clicking it opens (or closes) her Brain view, which is the
/// whole menu.
final class StatusMenu: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private weak var controller: PetController?

    init(controller: PetController) {
        super.init()
        let img = NSImage(systemSymbolName: "cat", accessibilityDescription: "kici")
            ?? NSImage(systemSymbolName: "pawprint", accessibilityDescription: "kici")
        img?.isTemplate = true
        item.button?.image = img
        // a stable name: macOS keeps the item's place in the menu bar across relaunches and rebuilds
        // (otherwise each new build lands at the far left, which on a notched or crowded bar is hidden)
        item.autosaveName = "com.scottstanley.kici.status"
        item.isVisible = true
        item.button?.target = self
        item.button?.action = #selector(toggle(_:))
        self.controller = controller
    }

    @objc private func toggle(_ sender: NSStatusBarButton) { controller?.toggleBrain() }
}

/// The menu's sections (the Brain view shows them on its boards).
/// A section's small title (hidden inside the Brain view, whose boards have their own).
struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    @Environment(\.sectionTitles) private var show
    var body: some View { if show { Text(text).font(.caption).foregroundStyle(.secondary) } }
}
private struct SectionTitlesKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues { var sectionTitles: Bool { get { self[SectionTitlesKey.self] } set { self[SectionTitlesKey.self] = newValue } } }

enum MenuSection: String, CaseIterable {
    case status = "Status", care = "Care", play = "Play", tricks = "Tricks", look = "Appearance"
    case pomodoro = "Pomodoro", ownWay = "On her own"
}

struct MenuSectionView: View {
    @ObservedObject var pet: PetController
    let section: MenuSection

    /// A toggle for something that happens on its own, with a button to make it happen right now.
    private func auto(_ title: String, _ on: Binding<Bool>, now: @escaping () -> Void, help: String? = nil) -> some View {
        HStack {
            Toggle(title, isOn: on).help(help ?? "")
            Spacer()
            Button(action: now) { Image(systemName: "play.fill") }
                .buttonStyle(.borderless)
                .help("Now")
        }
    }

    /// A toy from the shop: usable once bought; until then, locked (with where to get it).
    @ViewBuilder
    private func toy(_ title: String, _ id: String, on: Bool?, action: @escaping () -> Void, help: String) -> some View {
        let owned = pet.owns(id)
        let price = Economy.item(id)?.price ?? 0
        if let on {
            Toggle(isOn: Binding(get: { on }, set: { _ in action() })) { Label(title, systemImage: owned ? "" : "lock.fill").labelStyle(Lockable(locked: !owned)) }
                .toggleStyle(.kiciButton)
                .disabled(!owned)
                .help(owned ? help : "In the shop: \(price) fish")
        } else {
            Button(action: action) { Label(title, systemImage: owned ? "" : "lock.fill").labelStyle(Lockable(locked: !owned)) }
                .disabled(!owned)
                .help(owned ? help : "In the shop: \(price) fish")
        }
    }

    private struct Lockable: LabelStyle {
        let locked: Bool
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 3) {
                if locked { configuration.icon.font(.system(size: 9)) }
                configuration.title
            }
        }
    }

    var body: some View {
        let m = pet.metrics
        switch section {
        case .status:
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Status")
                meter("Hunger", m.hunger)
                meter("Engagement", m.engagement)
                row("Weight", m.weightStatus.rawValue.capitalized)
                row("Meals today", m.dailyMealsFed.formatted(.number.precision(.fractionLength(0...1))))
                row("Litter", m.pendingPoop ? "Needs scooping" : "Clean")
                row("Favourite toy", pet.favouriteToy.map { PetController.toyNames[$0] ?? $0 } ?? "Not yet")
                row("Favourite spot", pet.favouriteSpot ?? "Not yet")
                row("Visitor", pet.friendshipLabel)
                row("World", pet.clock.label)
                if pet.playableCats.count > 1 {
                    Picker("Playing as", selection: Binding(get: { pet.activeCat }, set: { pet.play(as: $0) })) {
                        ForEach(pet.playableCats, id: \.self) { Text($0).tag($0) }
                    }
                    .help("Guests she's best friends with can be played: each starts as a kitten with her own nature")
                }
            }
        case .care:
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Inventory")
                HStack {
                    Button("Full Meal") { pet.feed(.full) }
                        .disabled(!pet.canFeed(.full))
                    Button("Half Meal") { pet.feed(.half) }
                        .disabled(!pet.canFeed(.half))
                        .help("Only while overweight")
                    Spacer()
                    Button("Scoop") { pet.scoop() }
                        .disabled(!m.pendingPoop)
                }
                HStack {
                    if pet.economy.uses("shampoo") > 0 {
                        Button("Bath (\(pet.economy.uses("shampoo")))") { pet.giveBath() }
                    }
                    Button("Hide a treat") { pet.hideTreat() }
                        .help("Somewhere on the screen: she'll sniff it out")
                    if pet.clawsLong && pet.mind.isOn("claws") {
                        Button("Trim her claws") { pet.trimClaws() }
                            .help("They've grown long: they catch on the windows when she lands")
                    }
                    Spacer()
                }
            }
        case .play:
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Play")
                HStack {
                    Button("Treat (\(pet.treatsLeft))") { pet.giveTreat() }
                        .disabled(m.weightStatus == .sick)
                        .help("3 a day; more count as half a meal")
                    Button("Call") { pet.callHer() }
                        .help("Or press ⌃⌥K anywhere")
                    Spacer()
                }
                HStack {
                    toy("Laser", "laser", on: pet.laserOn, action: pet.toggleLaser,
                        help: "Pick up the pointer: click to switch the dot on and off, right-click to put it away")
                    toy("Brush", "brush", on: pet.brushOn, action: pet.toggleBrush, help: "Stroke back and forth over her")
                    toy("Feather", "feather", on: pet.featherOn, action: pet.toggleFeather,
                        help: "A feather on a string: dangle it over her, or hold it still for her to catch")
                    Spacer()
                }
                HStack {
                    Toggle("Box", isOn: Binding(get: { pet.boxOn }, set: { _ in pet.toggleBox() }))
                        .toggleStyle(.kiciButton)
                        .help("A cardboard box on the floor")
                    toy("Post", "post", on: pet.postOn, action: pet.togglePost,
                        help: "A scratching post: drag it to move it, click it to call her over")
                    toy("Toy", "toymouse", on: nil, action: pet.giveToy,
                        help: "A toy mouse: drag it and let go to throw it, and she'll fetch")
                    Button("Ball") { pet.giveBall() }
                        .help("She bats it about. If it goes off the screen, it's gone")
                    if pet.owns("paper") { Button("Paper") { pet.giveBall(kind: "paper") }.help("A crinkly paper ball") }
                    if pet.owns("yarn") { Button("Yarn") { pet.giveBall(kind: "yarn") }.help("It unravels as she bats it: click the ball to wind it back") }
                    if pet.owns("bubbles") || pet.economy.uses("bubbles") > 0 {
                        Toggle("Bubbles (\(pet.economy.uses("bubbles")))", isOn: Binding(get: { pet.bubblesOn }, set: { _ in pet.toggleBubbles() }))
                            .toggleStyle(.kiciButton)
                            .help("Click anywhere to blow bubbles; right-click to put the wand away")
                    }
                    Spacer()
                }
                HStack {
                    Toggle("Shop", isOn: Binding(get: { pet.shopOpen }, set: { _ in pet.toggleShop() }))
                        .toggleStyle(.kiciButton)
                        .help("Junior's kiosk comes up from below. Click Junior and she runs down to the counter")
                    if pet.economy.owns("bag") {
                        Toggle("Bag", isOn: Binding(get: { pet.bagOn }, set: { _ in pet.toggleBag() }))
                            .toggleStyle(.kiciButton)
                    }
                    toy("Mirror", "mirror", on: pet.mirrorOn, action: pet.toggleMirror,
                        help: "A floor mirror: drag it to move it. There's another cat in there")
                    if pet.economy.uses("catnip") > 0 {
                        Button("Catnip (\(pet.economy.uses("catnip")))") { pet.giveCatnip() }
                    }
                    if pet.economy.uses("sunlamp") > 0 {
                        Button("Sun lamp (\(pet.economy.uses("sunlamp")))") { pet.useSunLamp() }
                    }
                    Spacer()
                }
                HStack {
                    ForEach(Economy.flavours, id: \.self) { f in
                        if pet.economy.uses("treat_" + f) > 0 {
                            Button("\(f.capitalized) (\(pet.economy.uses("treat_" + f)))") { pet.giveTreat(flavour: f) }
                                .help(f == pet.economy.craving ? "The one she fancies today" : "")
                        }
                    }
                    Spacer()
                }
            }
        case .tricks:
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle("Tricks")
                ForEach(Tricks.all, id: \.id) { t in
                    HStack(spacing: 8) {
                        Text(t.name).frame(width: 64, alignment: .leading)
                        progressBar(pet.trickProgress(t.id), tint: Board.pink).frame(width: 70)
                            .help(pet.knowsTrick(t.id) ? "She knows it" : "Teach it: click her each time she does it")
                        if pet.lessonTrick == t.id {
                            Button("Stop") { pet.endLesson() }
                        } else {
                            Button("Teach") { pet.teach(t.id) }
                                .disabled(pet.lessonTrick != nil)
                                .help("A two-minute lesson. She'll try things: click her the moment she does it")
                        }
                        Button("Ask") { pet.ask(t.id) }
                            .disabled(pet.trickProgress(t.id) == 0)
                            .help("Once she knows it she mostly obliges. She is a cat")
                        Spacer()
                    }
                }
                HStack {
                    Button { pet.takePhoto() } label: { Label("Photo", systemImage: "camera") }
                        .help("Her, right now, in a little photo card: saved to Pictures/kici and copied to the clipboard")
                    Button("Album") { pet.openAlbum() }
                    Toggle("Candid shots", isOn: $pet.candidPhotos)
                        .help("Now and then (one a day at most) she gets caught in a moment worth keeping")
                    Spacer()
                }
                HStack {
                    Stepper(value: $pet.bedtimeHour, in: 19...26, step: 0.5) {
                        Text("Bedtime \(PetController.clockLabel(pet.bedtimeHour))")
                    }
                    .help("Past this, if you're still up, she yawns, lies across your window, then comes to get you")
                    Spacer()
                }
            }
        case .look:
            VStack(alignment: .leading, spacing: 5) {
                SectionTitle("Appearance")
                HStack {
                    Text("Opacity").frame(width: 62, alignment: .leading)
                    Slider(value: Binding(get: { pet.look.opacity }, set: { pet.setLook(opacity: $0) }), in: 0.15...1)
                }
                HStack {
                    Text("Outlines").frame(width: 62, alignment: .leading)
                    Slider(value: Binding(get: { pet.look.outline }, set: { pet.setLook(outline: $0) }), in: 0...1)
                }
                HStack {
                    Toggle("Inverted", isOn: Binding(get: { pet.look.inverted }, set: { pet.setLook(inverted: $0) }))
                    Toggle("Fade near pointer", isOn: Binding(get: { pet.look.fadeNear }, set: { pet.setLook(fadeNear: $0) }))
                        .help("Anything of hers fades right down while your pointer is close to it")
                }
                Stepper(value: $pet.basketIdleMinutes, in: 0...30, step: 1) {
                    Text(pet.basketIdleMinutes == 0 ? "Basket menu stays open" : "Basket menu closes after \(Int(pet.basketIdleMinutes)) min idle")
                }
                .help("Pick her up and drop her in the basket that swings out on the right: this menu opens. Left alone this long, she hops out")
                Toggle("Toys take clicks (⌃⌥T)", isOn: $pet.toyMode)
                    .help("Off: clicks go straight through her toys and props to what's underneath; hold ⌥ to grab one. On: they take clicks.")
                Toggle("Hide everything (⌃⌥H)", isOn: Binding(get: { pet.look.hidden }, set: { pet.setLook(hidden: $0) }))
                    .help("She carries on unseen, and nothing of hers takes a click, until you switch it back")
            }
            .toggleStyle(.kiciCheckbox)
            .controlSize(.small)
        case .pomodoro:
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    SectionTitle("Pomodoro")
                    Spacer()
                    Text("\(pet.pomo.phase == .work ? "Work" : "Break") \(pet.pomo.clock)\(pet.pomo.running ? "" : " (stopped)")")
                        .font(.caption.monospacedDigit())
                }
                HStack {
                    Button("Start") { pet.pomoStart() }.disabled(pet.pomo.running)
                    Button("Stop") { pet.pomoStop() }.disabled(!pet.pomo.running)
                    Button("Reset") { pet.pomoReset() }
                    Spacer()
                }
                HStack {
                    Text("Work")
                    TextField("", value: Binding(get: { pet.pomo.workMinutes }, set: { pet.setPomoMinutes(work: $0) }),
                              format: .number.precision(.fractionLength(0)))
                        .frame(width: 44).multilineTextAlignment(.trailing)
                    Text("Break")
                    TextField("", value: Binding(get: { pet.pomo.restMinutes }, set: { pet.setPomoMinutes(rest: $0) }),
                              format: .number.precision(.fractionLength(0)))
                        .frame(width: 44).multilineTextAlignment(.trailing)
                    Text("min").foregroundStyle(.secondary)
                    Spacer()
                }
                HStack(spacing: 6) {
                    Text("Test:").foregroundStyle(.secondary)
                    Button("Work done") { pet.pomoEndWork() }
                    Button("Click her") { pet.pomoClickHer() }
                    Button("Click timer") { pet.pomoClickTimer() }
                    Button("Break done") { pet.pomoEndBreak() }
                }
                .controlSize(.small)
            }
        case .ownWay:
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle("On her own")
                auto("Mice", $pet.miceOn, now: pet.mouseNow)
                auto("Birds", $pet.birdsOn, now: pet.birdNow)
                auto("Vacuum", $pet.vacuumOn, now: pet.vacuumNow, help: "She rides it")
                auto("Visitor cat", $pet.visitorOn, now: pet.visitorNow, help: "A stray; they get friendlier with each visit")
                auto("Zoomies", $pet.zoomiesOn, now: pet.zoomiesNow, help: "Mostly in the evening")
                auto("Knocking things off", $pet.knockOn, now: pet.knockNow, help: "Click the thing to save it")
                auto("Gifts", $pet.giftsOn, now: pet.giftNow, help: "A toy now and then, when she's very engaged")
                auto("Hide and seek", $pet.hideSeekOn, now: pet.hideNow, help: "After 20 minutes without attention")
                auto("Break reminders", $pet.breakBuddyOn, now: pet.breakNow, help: "After 50 minutes of typing")
            }
            .toggleStyle(.kiciSwitch).controlSize(.small)
        }
    }

    private func stateLabel(_ m: PetMetrics) -> String {
        if m.weightStatus == .sick { return "sick" }
        if m.isSad { return "sad" }
        return m.petState.rawValue
    }

    @Environment(\.onBoard) private var onBoard

    /// A progress bar: the game's on a board, the system's otherwise.
    @ViewBuilder
    private func progressBar(_ v: Double, tint: Color) -> some View {
        if onBoard {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Board.cream).overlay(Capsule().strokeBorder(Board.ink, lineWidth: 1.2))
                    Capsule().fill(tint).frame(width: max(8, g.size.width * min(max(v, 0), 1)))
                        .overlay(Capsule().strokeBorder(Board.ink, lineWidth: 1.2))
                }
            }
            .frame(height: 9)
        } else {
            ProgressView(value: min(max(v, 0), 1))
        }
    }

    @ViewBuilder
    private func meter(_ label: String, _ v: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                Spacer()
                Text(v.formatted(.percent.precision(.fractionLength(0)))).foregroundStyle(.secondary).monospacedDigit()
            }
            if onBoard {
                // on a board: a bar in the game's colours
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Board.cream).overlay(Capsule().strokeBorder(Board.ink, lineWidth: 1.3))
                        Capsule().fill(label == "Hunger" ? Board.pink : Board.lilac)
                            .frame(width: max(10, g.size.width * min(max(v, 0), 1)))
                            .overlay(Capsule().strokeBorder(Board.ink, lineWidth: 1.3))
                    }
                }
                .frame(height: 10)
            } else {
                ProgressView(value: min(max(v, 0), 1))
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        }
    }
}
