import AppKit
import SwiftUI
import KiciCore

/// A behaviour as the Brain window lists it: a switch (if it can be switched) and a "do it now".
struct BehaviourRow: Identifiable {
    let id: String
    let title: String
    let group: String
    var help: String = ""
    var isOn: Binding<Bool>?
    /// How likely she is to bother, each time (0...1), for things set off by what you do.
    var chance: Binding<Double>?
    var run: (() -> Void)?
}

/// The Brain window: how this kici has developed, and every dial, on one big board in the game's style.
final class BrainWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    static let size = CGSize(width: 1780, height: 1040)
    /// Closed (its close button, Close, Esc...).
    var onClose: (() -> Void)?
    var isShown: Bool { window?.isVisible ?? false }
    var frame: CGRect { window?.frame ?? .zero }

    func close() { window?.close() }
    func windowWillClose(_ notification: Notification) { onClose?() }

    func show(pet: PetController) {
        if window == nil {
            let w = NSWindow(contentRect: CGRect(origin: .zero, size: Self.size),
                             styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "\(pet.activeCat)'s brain"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.backgroundColor = NSColor(red: 1.0, green: 0.96, blue: 0.92, alpha: 1)
            w.contentViewController = NSHostingController(rootView: BrainView(pet: pet))
            w.setContentSize(Self.size)
            w.center()
            w.delegate = self
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - the pieces

/// A board with a title (the menu's planks).
private struct Card<C: View>: View {
    let title: String
    let icon: String
    @ViewBuilder var content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 13, weight: .bold))
                Text(title).font(.system(size: 15, weight: .heavy, design: .rounded))
                Spacer(minLength: 0)
            }
            content
        }
        .padding(.horizontal, 14).padding(.top, 18).padding(.bottom, 12)
        .background(Plank())
    }
}

/// A wooden slider with a paw for a knob.
private struct PawSlider: View {
    @Binding var value: Double
    var disabled = false
    var tint: Color = Board.lilac
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, v = min(1, max(0, value))
            ZStack(alignment: .leading) {
                Capsule().fill(Board.cream).overlay(Capsule().strokeBorder(Board.ink, lineWidth: 1.5))
                Capsule().fill(tint).frame(width: max(14, w * v)).overlay(Capsule().strokeBorder(Board.ink, lineWidth: 1.5))
                ZStack {
                    Circle().fill(Board.woodLight).overlay(Circle().strokeBorder(Board.ink, lineWidth: 1.5))
                    Image(systemName: "pawprint.fill").font(.system(size: 8)).foregroundStyle(Board.ink)
                }
                .frame(width: 18, height: 18)
                .offset(x: (w - 18) * v)
            }
            .frame(height: 14)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                guard !disabled else { return }
                value = min(1, max(0, d.location.x / w))
            })
            .opacity(disabled ? 0.55 : 1)
        }
        .frame(height: 20)
    }
}

/// A ring gauge.
private struct Ring: View {
    let value: Double
    let label: String
    let icon: String
    let tint: Color
    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Board.cream, lineWidth: 11)
                Circle().stroke(Board.ink, lineWidth: 1.2).padding(-6)
                Circle().stroke(Board.ink, lineWidth: 1.2).padding(6)
                Circle().trim(from: 0, to: min(1, max(0, value)))
                    .stroke(tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Image(systemName: icon).font(.system(size: 15, weight: .bold))
                    Text("\(Int((value * 100).rounded()))%").font(.system(size: 13, weight: .heavy, design: .rounded)).monospacedDigit()
                }
            }
            .frame(width: 84, height: 84)
            Text(label).font(.system(size: 12, weight: .semibold, design: .rounded))
        }
    }
}

/// Five hearts; tap one to set it.
private struct Hearts: View {
    let value: Double
    let set: (Double) -> Void
    var body: some View {
        HStack(spacing: 1) {
            ForEach(0..<5) { i in
                let fill = value * 5 - Double(i)
                Image(systemName: fill >= 0.75 ? "heart.fill" : fill >= 0.25 ? "heart.lefthalf.filled" : "heart")
                    .font(.system(size: 9))
                    .foregroundStyle(fill >= 0.25 ? Board.pink : Board.ink.opacity(0.35))
                    .onTapGesture { set(Double(i + 1) / 5) }
            }
        }
    }
}

/// Something she has learned (lit) or not yet (dim). Tap to switch.
private struct Badge: View {
    let icon: String
    let name: String
    let on: Bool
    let toggle: () -> Void
    var body: some View {
        Button(action: toggle) {
            VStack(spacing: 3) {
                ZStack {
                    Circle().fill(on ? Board.lilac : Board.cream)
                    Circle().strokeBorder(Board.ink, lineWidth: on ? 2 : 1.2)
                    Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Board.ink.opacity(on ? 1 : 0.35))
                }
                .frame(width: 40, height: 40)
                Text(name).font(.system(size: 9, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center).lineLimit(2).frame(width: 66, height: 24, alignment: .top)
                    .opacity(on ? 1 : 0.55)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - the window

struct BrainView: View {
    @ObservedObject var pet: PetController
    @State private var page: Int
    init(pet: PetController, page: Int = 0) { self.pet = pet; _page = State(initialValue: page) }

    var body: some View {
        Group {
            if page == 0 { herPage } else if page == 1 { KeepsakesPage(pet: pet) } else if page == 2 { HomePage(pet: pet) } else { HouseholdPage(pet: pet) }
        }
        .padding(.horizontal, 14).padding(.top, 34).padding(.bottom, 12)
        .frame(width: BrainWindowController.size.width, height: BrainWindowController.size.height, alignment: .topLeading)
        .background(Board.cream)
        .foregroundStyle(Board.ink)
        .fontDesign(.rounded)
        .buttonStyle(BoardButtonStyle())
        .environment(\.onBoard, true)
        .environment(\.sectionTitles, false)
        .environment(\.colorScheme, .light)
        .tint(Board.lilac)
        .overlay(alignment: .top) {
            HStack(spacing: 6) {
                Button { page = 0 } label: { Label("Her", systemImage: "pawprint.fill") }.buttonStyle(BoardPegStyle(on: page == 0))
                Button { page = 1 } label: { Label("Keepsakes", systemImage: "book.closed.fill") }.buttonStyle(BoardPegStyle(on: page == 1))
                Button { page = 2 } label: { Label("Home", systemImage: "house.fill") }.buttonStyle(BoardPegStyle(on: page == 2))
                Button { page = 3 } label: { Label("Household", systemImage: "person.3.fill") }.buttonStyle(BoardPegStyle(on: page == 3))
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.top, 5)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 6) {
                Button { pet.closeBrain() } label: { Label("Close", systemImage: "xmark") }
                    .keyboardShortcut(.cancelAction)
                    .help("Close (Esc)")
                Button { NSApp.terminate(nil) } label: { Label("Quit kici", systemImage: "power") }
                    .help("Quit kici altogether")
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.top, 5).padding(.trailing, 14)
        }
    }

    private var herPage: some View {
        HStack(alignment: .top, spacing: 12) {
            herColumn.frame(width: 280)
            VStack(spacing: 12) {
                traitsColumn
                Card(title: "Appearance", icon: "eye.fill") { MenuSectionView(pet: pet, section: .look) }
                Spacer(minLength: 0)
            }
            .frame(width: 250)
            knowledgeColumn.frame(width: 360)
            doingColumn.frame(width: 352)
            behavioursColumn.frame(width: 458)
        }
    }

    // MARK: her

    private var herColumn: some View {
        let mind = pet.mind
        return VStack(spacing: 12) {
            Card(title: pet.activeCat, icon: "pawprint.fill") {
                HStack(alignment: .top, spacing: 12) {
                    portraitTile
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(mind.age)").font(.system(size: 40, weight: .heavy, design: .rounded))
                            Text("age").font(.system(size: 13, weight: .semibold))
                        }
                        Text(mind.stage.rawValue.capitalized + (mind.isFixed ? " · born this way" : ""))
                            .font(.system(size: 13, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Capsule().fill(stageColour(mind.stage))).overlay(Capsule().strokeBorder(Board.ink, lineWidth: 1.2))
                        Text("\(mind.developed) developed").font(.system(size: 11)).opacity(0.7)
                        HStack(spacing: 4) {
                            Image(systemName: "fish.fill"); Text("\(pet.economy.fish)").font(.system(size: 15, weight: .heavy)).monospacedDigit()
                            Button("+5") { pet.setFish(pet.economy.fish + 5) }
                        }
                    }
                }
                stageTrack(age: mind.age)
                HStack(spacing: 5) {
                    Toggle("Pin age", isOn: Binding(get: { mind.ageOverride != nil }, set: { pet.setAgeOverride($0 ? mind.age : nil) }))
                        .toggleStyle(.kiciSwitch)
                    Button("Kitten") { pet.setAgeOverride(0) }
                    Button("Adult") { pet.setAgeOverride(Mind.adultAt + 6) }
                    Button("Senior") { pet.setAgeOverride(Mind.seniorAt + 2) }
                }
                .font(.system(size: 11))
            }
            Card(title: "Right now", icon: "heart.text.square") {
                HStack(spacing: 18) {
                    Ring(value: pet.metrics.hunger, label: "Hunger", icon: "fork.knife", tint: Board.pink)
                    Ring(value: pet.metrics.engagement, label: "Engagement", icon: "sparkles", tint: Board.lilac)
                }
                .frame(maxWidth: .infinity)
                HStack { Image(systemName: "fork.knife").frame(width: 16); PawSlider(value: Binding(get: { pet.metrics.hunger }, set: { pet.setHunger($0) }), tint: Board.pink) }
                HStack { Image(systemName: "sparkles").frame(width: 16); PawSlider(value: Binding(get: { pet.metrics.engagement }, set: { pet.setEngagement($0) })) }
                HStack(spacing: 6) {
                    chip(pet.crossReason == nil ? "face.smiling" : "exclamationmark.bubble", pet.crossReason ?? "Content")
                    chip("tray", pet.metrics.protestPile ? "Protest!" : "\(pet.metrics.litterCount) in tray")
                    if let t = pet.favouriteToy { chip("star.fill", PetController.toyNames[t] ?? t) }
                }
            }
            Card(title: "The world", icon: pet.clock.night ? "moon.stars.fill" : "sun.max.fill") {
                HStack(spacing: 6) {
                    peg("sun.max.fill", on: !pet.clock.night) { pet.setWorld(night: false, held: true) }
                    peg("moon.fill", on: pet.clock.night) { pet.setWorld(night: true, held: true) }
                }
                HStack(spacing: 5) {
                    ForEach(WorldClock.Weather.allCases, id: \.self) { w in
                        peg(weatherIcon(w), on: pet.clock.weather == w) { pet.setWorld(weather: w, held: true) }
                            .help(w.rawValue.capitalized)
                    }
                }
                HStack {
                    Toggle("Hold", isOn: Binding(get: { pet.clock.held }, set: { pet.setWorld(held: $0) })).toggleStyle(.kiciSwitch)
                    Button("Roll now") { pet.rollWorld() }
                    Spacer()
                    Text(pet.clock.label).font(.system(size: 11)).opacity(0.7)
                }
            }
            Card(title: "Testing", icon: "wrench.and.screwdriver") {
                HStack {
                    Toggle("Test mode", isOn: Binding(get: { pet.testMode }, set: { pet.setTestMode($0) })).toggleStyle(.kiciSwitch)
                    Toggle("All unlocked", isOn: Binding(get: { pet.economy.everythingUnlocked }, set: { pet.setEverythingUnlocked($0) })).toggleStyle(.kiciSwitch)
                }
                if pet.testMode {
                    Text("Nothing is being saved: switch it off to put everything back.").font(.system(size: 11, weight: .semibold)).foregroundStyle(.orange)
                }
                HStack {
                    if pet.playableCats.count > 1 {
                        Picker("Playing as", selection: Binding(get: { pet.activeCat }, set: { pet.play(as: $0) })) {
                            ForEach(pet.playableCats, id: \.self) { Text($0).tag($0) }
                        }.frame(width: 170)
                    }
                    Spacer()
                    Button("Reset brain") { pet.resetMind() }
                }
                .font(.system(size: 11))
            }
            Spacer(minLength: 0)
        }
    }

    private var portraitTile: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 10).fill(LinearGradient(
                colors: pet.clock.night ? [Color(red: 0.42, green: 0.36, blue: 0.56), Color(red: 0.23, green: 0.25, blue: 0.42)]
                                        : [Color(red: 0.81, green: 0.90, blue: 1.0), Color(red: 1.0, green: 0.91, blue: 0.84)],
                startPoint: .top, endPoint: .bottom))
            if let img = pet.portrait() {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFit().frame(width: 150, height: 150).offset(y: 18)
            }
            Image(systemName: weatherIcon(pet.clock.weather)).font(.system(size: 15, weight: .bold))
                .foregroundStyle(pet.clock.night ? Board.cream : Board.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(7)
        }
        .frame(width: 130, height: 130)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Board.ink, lineWidth: 2))
    }

    private func stageTrack(age: Int) -> some View {
        let top = Double(Mind.seniorAt + 10)
        return GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    Rectangle().fill(Board.pink).frame(width: w * Double(Mind.adultAt) / top)
                    Rectangle().fill(Board.lilac).frame(width: w * Double(Mind.seniorAt - Mind.adultAt) / top)
                    Rectangle().fill(Color(red: 0.82, green: 0.82, blue: 0.86))
                }
                .clipShape(Capsule()).overlay(Capsule().strokeBorder(Board.ink, lineWidth: 1.5))
                .frame(height: 12)
                Image(systemName: "arrowtriangle.down.fill").font(.system(size: 12))
                    .offset(x: w * min(1, Double(age) / top) - 6, y: -11)
                HStack {
                    Text("kitten"); Spacer(); Text("adult"); Spacer(); Text("senior")
                }
                .font(.system(size: 9, weight: .semibold)).offset(y: 15)
            }
        }
        .frame(height: 34)
    }

    // MARK: things to do with her

    private var doingColumn: some View {
        VStack(spacing: 12) {
            Card(title: "Care", icon: "fork.knife") { MenuSectionView(pet: pet, section: .care) }
            Card(title: "Play", icon: "tennisball.fill") { MenuSectionView(pet: pet, section: .play) }
            Card(title: "Tricks, photos, bedtime", icon: "star.fill") { MenuSectionView(pet: pet, section: .tricks) }
            Card(title: "Pomodoro", icon: "timer") { MenuSectionView(pet: pet, section: .pomodoro) }
            Spacer(minLength: 0)
        }
        .font(.system(size: 12, design: .rounded))
    }

    // MARK: temperament

    private var traitsColumn: some View {
        let mind = pet.mind
        return Card(title: mind.isFixed ? "Temperament (from birth)" : "Temperament", icon: "dial.medium") {
            VStack(spacing: 4) {
                ForEach(Mind.traitCatalog, id: \.id) { t in
                    let v = mind.trait(t.id)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Image(systemName: traitIcon(t.id)).frame(width: 18)
                            Text(t.name).font(.system(size: 12, weight: .bold))
                            if abs(v - (mind.baseline?[t.id] ?? 0.5)) >= 0.1 {
                                Image(systemName: "sparkle").font(.system(size: 9)).help("Counts toward her age")
                            }
                            Spacer()
                            Text("\(Int((v * 100).rounded()))").font(.system(size: 11, weight: .heavy)).monospacedDigit()
                        }
                        PawSlider(value: Binding(get: { v }, set: { pet.setTrait(t.id, $0) }), disabled: mind.isFixed)
                        HStack { Text(t.low); Spacer(); Text(t.high) }.font(.system(size: 9)).opacity(0.65)
                    }
                    .help(t.does)
                }
            }
        }
    }

    // MARK: what she knows, and who

    private var knowledgeColumn: some View {
        let mind = pet.mind
        let habits = mind.learned.keys.filter { $0.hasPrefix("habit_") }.sorted()
        return VStack(spacing: 12) {
            Card(title: "Learned", icon: "graduationcap.fill") {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(70), spacing: 2), count: 5), spacing: 4) {
                    ForEach(Mind.learnedCatalog.filter { !$0.id.hasPrefix("trick_") }, id: \.id) { l in
                        Badge(icon: learnedIcon(l.id), name: l.name, on: mind.knows(l.id)) { pet.setLearned(l.id, !mind.knows(l.id)) }
                            .help(l.how)
                    }
                    ForEach(habits, id: \.self) { h in
                        Badge(icon: "pawprint.circle", name: "\(h.dropFirst(6))'s habit", on: true) { pet.setLearned(h, false) }
                            .help(GuestCat.named(String(h.dropFirst(6)))?.blurb ?? "")
                    }
                }
                HStack(spacing: 10) {
                    ForEach(Tricks.all, id: \.id) { t in
                        VStack(spacing: 3) {
                            ZStack {
                                Circle().trim(from: 0, to: pet.trickProgress(t.id)).stroke(Board.pink, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                Circle().strokeBorder(Board.ink, lineWidth: 1.2)
                                Image(systemName: trickIcon(t.id)).font(.system(size: 13, weight: .bold))
                                if pet.knowsTrick(t.id) { Image(systemName: "star.fill").font(.system(size: 9)).offset(x: 13, y: -13) }
                            }
                            .frame(width: 36, height: 36)
                            Text(t.name).font(.system(size: 9, weight: .semibold))
                        }
                        .help("\(t.name): \(Int(pet.trickProgress(t.id) * 100))%")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            Card(title: "Cats she knows", icon: "cat.fill") {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(68), spacing: 4), count: 5), spacing: 5) {
                    ForEach(pet.guestNames, id: \.self) { name in
                        let f = mind.friendships[name] ?? 0
                        let open = pet.guestUnlocked(name)
                        VStack(spacing: 1) {
                            Button { pet.summon(name) } label: {
                                ZStack(alignment: .topTrailing) {
                                    Circle().fill(Board.woodLight).overlay(Circle().strokeBorder(Board.ink, lineWidth: f >= 1 ? 2.4 : 1.2))
                                    if let img = pet.guestPortrait(name) {
                                        Image(nsImage: img).resizable().interpolation(.high).scaledToFill()
                                            .frame(width: 64, height: 64).offset(y: 8)
                                            .frame(width: 46, height: 46).clipShape(Circle())
                                    }
                                    if !open { Image(systemName: "lock.fill").font(.system(size: 9)).padding(3).background(Circle().fill(Board.cream)) }
                                    else if pet.economy.canPlay(name) { Image(systemName: "crown.fill").font(.system(size: 9)).padding(3).background(Circle().fill(Board.lilac)) }
                                }
                                .frame(width: 46, height: 46)
                                .opacity(open || f > 0 ? 1 : 0.5)
                            }
                            .buttonStyle(.plain)
                            .help("\(name) · \(GuestCat.level(f))\n\(GuestCat.named(name)?.blurb ?? "")\nClick to bring \(name) in now")
                            Text(name).font(.system(size: 9, weight: .bold)).lineLimit(1)
                            Hearts(value: f) { pet.setFriendship(name, $0) }
                        }
                    }
                }
                HStack {
                    Image(systemName: "fork.knife"); Text("Fancies \(pet.economy.craving) treats today").font(.system(size: 11))
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: behaviours

    private var behavioursColumn: some View {
        let rows = pet.behaviourRows
        let groups = Array(Set(rows.map(\.group))).sorted()
        return Card(title: "What she does", icon: "switch.2") {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(groups, id: \.self) { g in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Image(systemName: groupIcon(g)).font(.system(size: 10, weight: .bold))
                            Text(g).font(.system(size: 11, weight: .heavy))
                        }
                        FlowChips(rows: rows.filter { $0.group == g })
                    }
                }
            }
        }
    }

    // MARK: little things

    private func chip(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 3) { Image(systemName: icon); Text(text).lineLimit(1) }
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(Board.woodLight)).overlay(Capsule().strokeBorder(Board.ink, lineWidth: 1.1))
    }

    private func peg(_ icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 12, weight: .bold)) }
            .buttonStyle(BoardPegStyle(on: on))
    }

    private func stageColour(_ s: Mind.Stage) -> Color {
        switch s { case .kitten: return Board.pink; case .adult: return Board.lilac; case .senior: return Color(red: 0.82, green: 0.82, blue: 0.86) }
    }

    private func weatherIcon(_ w: WorldClock.Weather) -> String {
        switch w.rawValue {
        case "clear": return "sun.max.fill"; case "cloudy": return "cloud.fill"; case "rain": return "cloud.rain.fill"
        case "storm": return "cloud.bolt.fill"; case "snow": return "snowflake"; case "heat": return "thermometer.sun.fill"
        default: return "cloud.sun.fill"
        }
    }

    private func traitIcon(_ id: String) -> String {
        ["obedience": "hand.point.up.fill", "patience": "hourglass", "pride": "crown.fill", "novelty": "sparkles",
         "boldness": "bolt.fill", "sociability": "person.2.fill", "mischief": "theatermasks.fill", "finicky": "nose.fill",
         "playfulness": "figure.play", "affection": "heart.fill", "curiosity": "magnifyingglass"][id] ?? "circle"
    }

    private func learnedIcon(_ id: String) -> String {
        ["favToy": "star.fill", "favSpot": "mappin.and.ellipse", "schedule": "clock.fill", "bowlSpot": "fork.knife",
         "litterHabit": "tray.fill", "marked": "seal.fill", "seenTV": "tv.fill", "vacuumRider": "circle.circle.fill",
         "ballPlayer": "circle.fill", "fetcher": "arrow.uturn.backward", "boxSitter": "shippingbox.fill",
         "postScratcher": "scribble", "pomodoro": "timer", "mirror": "rectangle.portrait.fill"][id] ?? "sparkles"
    }

    private func trickIcon(_ id: String) -> String {
        ["sit": "arrow.down.to.line", "highfive": "hand.raised.fill", "spin": "arrow.triangle.2.circlepath", "liedown": "bed.double.fill"][id] ?? "star"
    }

    private func groupIcon(_ g: String) -> String {
        let s = g.lowercased()
        if s.contains("other cats") { return "cat.fill" }
        if s.contains("you") { return "person.fill" }
        if s.contains("world") { return "globe.europe.africa.fill" }
        if s.contains("temperament") { return "dial.medium" }
        if s.contains("care") || s.contains("food") { return "fork.knife" }
        return "pawprint.fill"
    }
}

/// Behaviours as chips that wrap: on (lilac) or off; tap to switch; ▶ to do it now; a chance slider where
/// it has one.
private struct FlowChips: View {
    let rows: [BehaviourRow]
    var body: some View {
        FlowLayout(spacing: 3) {
            ForEach(rows) { r in BehaviourChip(row: r) }
        }
    }
}

private struct BehaviourChip: View {
    let row: BehaviourRow
    var body: some View {
        let on = row.isOn?.wrappedValue ?? true
        HStack(spacing: 4) {
            Text(row.title).font(.system(size: 9.5, weight: .semibold)).lineLimit(1)
            if let c = row.chance {
                PawSlider(value: c).frame(width: 54)
                Text("\(Int((c.wrappedValue * 100).rounded()))%").font(.system(size: 9, weight: .heavy)).monospacedDigit()
            }
            if let run = row.run {
                Button(action: run) { Image(systemName: "play.fill").font(.system(size: 6)) }
                    .buttonStyle(.plain)
                    .frame(width: 13, height: 13)
                    .background(Circle().fill(Board.woodLight)).overlay(Circle().strokeBorder(Board.ink, lineWidth: 1))
                    .help("Now")
            }
        }
        .padding(.leading, 7).padding(.trailing, row.run == nil ? 7 : 2).padding(.vertical, 2)
        .background(Capsule().fill(on ? Board.lilac : Board.cream))
        .overlay(Capsule().strokeBorder(Board.ink, lineWidth: on ? 1.5 : 1))
        .opacity(on ? 1 : 0.6)
        .onTapGesture { if let b = row.isOn { b.wrappedValue.toggle() } }
        .help(row.help.isEmpty ? (on ? "On: tap to switch off" : "Off: tap to switch on") : row.help)
    }
}

/// Lays its children out left to right, wrapping onto new lines.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 4
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 400
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x + z.width > w && x > 0 { x = 0; y += line + spacing; line = 0 }
            x += z.width + spacing; line = max(line, z.height)
        }
        return CGSize(width: w, height: y + line)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, line: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x + z.width > b.maxX && x > b.minX { x = b.minX; y += line + spacing; line = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(z))
            x += z.width + spacing; line = max(line, z.height)
        }
    }
}

// MARK: - the Keepsakes page

private struct KeepsakesPage: View {
    @ObservedObject var pet: PetController

    var body: some View {
        let k = pet.keepsakes
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 12) {
                Card(title: "Sticker book", icon: "seal.fill") {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(70), spacing: 4), count: 5), spacing: 6) {
                        ForEach(Keepsakes.stickers, id: \.id) { st in
                            let got = k.stickers[st.id]
                            VStack(spacing: 3) {
                                ZStack {
                                    Circle().fill(got != nil ? Board.pink : Board.cream)
                                    Circle().strokeBorder(Board.ink, style: StrokeStyle(lineWidth: got != nil ? 2 : 1.2, dash: got != nil ? [] : [3, 3]))
                                    Image(systemName: st.icon).font(.system(size: 17, weight: .semibold)).opacity(got != nil ? 1 : 0.25)
                                }
                                .frame(width: 44, height: 44)
                                .rotationEffect(.degrees(got != nil ? Double((st.id.hashValue % 9) - 4) : 0))
                                Text(st.name).font(.system(size: 9, weight: .semibold)).multilineTextAlignment(.center)
                                    .lineLimit(2).frame(width: 68, height: 24, alignment: .top).opacity(got != nil ? 1 : 0.45)
                            }
                            .help(got.map { "Earned \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "Not yet")
                        }
                    }
                    Text("\(k.stickers.count) of \(Keepsakes.stickers.count)").font(.system(size: 11, weight: .bold)).frame(maxWidth: .infinity, alignment: .trailing)
                }
                Spacer(minLength: 0)
            }
            .frame(width: 400)
            VStack(spacing: 12) {
                Card(title: "Diary", icon: "book.fill") {
                    let days = k.diary.keys.sorted(by: >).prefix(14)
                    if days.isEmpty { Text("Nothing yet: she's only just arrived.").font(.system(size: 12)).opacity(0.7) }
                    ForEach(Array(days), id: \.self) { d in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(Self.short(d)).font(.system(size: 11, weight: .heavy)).frame(width: 54, alignment: .leading)
                            Text(Keepsakes.line(k.diary[d] ?? [:])).font(.system(size: 12))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 2)
                        .background(d == Keepsakes.day(Date()) ? RoundedRectangle(cornerRadius: 6).fill(Board.woodLight) : nil)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: 430)
            VStack(spacing: 12) {
                Card(title: "The last week", icon: "chart.xyaxis.line") {
                    graph("Hunger", k.history.map(\.hunger), Board.pink)
                    graph("Engagement", k.history.map(\.engagement), Board.lilac)
                    Text("Play each day").font(.system(size: 11, weight: .bold))
                    playBars(k)
                }
                Card(title: "Photo album", icon: "photo.on.rectangle.angled") {
                    let photos = pet.albumPhotos()
                    if photos.isEmpty { Text("No photos yet: try Photo on the Her page.").font(.system(size: 12)).opacity(0.7) }
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), spacing: 6), count: 4), spacing: 6) {
                        ForEach(photos, id: \.self) { url in
                            Button { NSWorkspace.shared.open(url) } label: {
                                if let img = pet.albumThumb(url) {
                                    Image(nsImage: img).resizable().scaledToFit().frame(width: 84, height: 100)
                                }
                            }
                            .buttonStyle(.plain)
                            .help(url.deletingPathExtension().lastPathComponent)
                        }
                    }
                    Button("Open the album") { pet.openAlbum() }
                }
                Spacer(minLength: 0)
            }
            .frame(width: 420)
            VStack(spacing: 12) {
                Card(title: "Streak", icon: "flame.fill") {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "flame.fill").font(.system(size: 30)).foregroundStyle(k.streak > 0 ? Board.pink : Board.ink.opacity(0.3))
                        Text("\(k.streak)").font(.system(size: 40, weight: .heavy))
                        Text(k.streak == 1 ? "day" : "days").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Text("best \(k.bestStreak)").font(.system(size: 11)).opacity(0.7)
                    }
                    HStack(spacing: 8) {
                        Label("Fed", systemImage: k.todayFed ? "checkmark.circle.fill" : "circle")
                        Label("Played 5 min", systemImage: k.todayPlayed ? "checkmark.circle.fill" : "circle")
                    }
                    .font(.system(size: 11, weight: .semibold))
                    HStack(spacing: 5) {
                        ForEach(Keepsakes.streakRewards.keys.sorted(), id: \.self) { d in
                            VStack(spacing: 1) {
                                Text("\(d)d").font(.system(size: 11, weight: .heavy))
                                HStack(spacing: 1) { Image(systemName: "fish.fill"); Text("\(Keepsakes.streakRewards[d]!)") }.font(.system(size: 9))
                            }
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Capsule().fill(k.bestStreak >= d ? Board.lilac : Board.cream))
                            .overlay(Capsule().strokeBorder(Board.ink, lineWidth: 1.1))
                        }
                    }
                }
                Card(title: "Today's wish", icon: "sparkles") {
                    if let w = pet.todaysWish {
                        HStack(spacing: 10) {
                            ZStack {
                                Circle().fill(k.wishGranted ? Board.lilac : Board.woodLight).overlay(Circle().strokeBorder(Board.ink, lineWidth: 1.5))
                                Image(systemName: w.icon).font(.system(size: 20, weight: .bold))
                            }
                            .frame(width: 50, height: 50)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("She'd like \(w.name).").font(.system(size: 13, weight: .bold))
                                Text(k.wishGranted ? "Granted. She's delighted." : "Grant it for \(Keepsakes.wishFish) fish.").font(.system(size: 11)).opacity(0.75)
                            }
                        }
                    }
                }
                Card(title: "Birthday", icon: "birthday.cake.fill") {
                    if let b = k.bornOn {
                        Text("Arrived \(b.formatted(date: .long, time: .omitted))").font(.system(size: 12, weight: .semibold))
                        let days = Calendar.current.dateComponents([.day], from: b, to: Date()).day ?? 0
                        Text(days < 365 ? "\(days) days with you" : "\(k.years(Date())) years with you").font(.system(size: 12))
                        Text("Next birthday: \(Self.nextBirthday(b).formatted(date: .abbreviated, time: .omitted))").font(.system(size: 11)).opacity(0.7)
                    }
                    Button("Celebrate now") { pet.celebrateBirthday() }.help("Testing: a party hat, a cake, and her best friend")
                }
                Spacer(minLength: 0)
            }
            .frame(width: 330)
        }
    }

    private func graph(_ name: String, _ v: [Double], _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.system(size: 11, weight: .bold))
            GeometryReader { g in
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Board.cream).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Board.ink, lineWidth: 1.1))
                    if v.count > 1 {
                        Path { p in
                            for (i, x) in v.enumerated() {
                                let pt = CGPoint(x: 6 + (g.size.width - 12) * Double(i) / Double(v.count - 1),
                                                 y: g.size.height - 6 - (g.size.height - 12) * min(1, max(0, x)))
                                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                            }
                        }
                        .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
                    } else {
                        Text("Filling in: one point every ten minutes").font(.system(size: 10)).opacity(0.6)
                    }
                }
            }
            .frame(height: 70)
        }
    }

    private func playBars(_ k: Keepsakes) -> some View {
        let days = (0..<7).reversed().map { Keepsakes.day(Date().addingTimeInterval(-86400 * Double($0))) }
        let mins = days.map { Double(k.diary[$0]?["playsec"] ?? 0) / 60 }
        let top = max(10, mins.max() ?? 10)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(zip(days, mins)), id: \.0) { d, m in
                VStack(spacing: 2) {
                    Text("\(Int(m))").font(.system(size: 8, weight: .bold)).monospacedDigit()
                    RoundedRectangle(cornerRadius: 3).fill(Board.lilac).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Board.ink, lineWidth: 1))
                        .frame(width: 34, height: max(3, 60 * m / top))
                    Text(Self.short(d)).font(.system(size: 8))
                }
            }
        }
        .frame(height: 90, alignment: .bottom)
    }

    static func short(_ day: String) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: day) else { return day }
        let o = DateFormatter(); o.dateFormat = "EEE d"
        return o.string(from: d)
    }
    static func nextBirthday(_ born: Date) -> Date {
        let cal = Calendar.current
        var c = cal.dateComponents([.month, .day], from: born)
        c.year = cal.component(.year, from: Date())
        var d = cal.date(from: c) ?? Date()
        if d < cal.startOfDay(for: Date()) { c.year! += 1; d = cal.date(from: c) ?? d }
        return d
    }
}

// MARK: - the Home page

private struct HomePage: View {
    @ObservedObject var pet: PetController
    private let names = ["fountain": "Water fountain", "feeder": "Puzzle feeder", "tank": "Fish tank", "plant": "Houseplant",
                         "grass": "Cat grass", "bed": "Heated bed", "trash": "Kitchen bin", "stool": "Step stool",
                         "cattree": "Cat tree", "blanket": "Blanket", "windup": "Wind-up mouse", "hammock": "Hammock"]
    var body: some View {
        let _ = pet.homeVersion
        HStack(alignment: .top, spacing: 12) {
            Card(title: "Her home", icon: "house.fill") {
                if pet.homeItems.isEmpty {
                    Text("Nothing yet: the shop's Home tab has a fountain, a bed, a cat tree and more.").font(.system(size: 12)).opacity(0.75)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(150), spacing: 10), count: 4), spacing: 10) {
                    ForEach(pet.homeItems, id: \.self) { id in
                        VStack(spacing: 6) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10).fill(pet.isOut(id) ? Board.lilac : Board.woodLight)
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Board.ink, lineWidth: 1.5))
                                if let img = SpriteLibrary.shared?.propImage(id == "plant" ? "plant2" : id) {
                                    Image(nsImage: img).resizable().interpolation(.high).scaledToFit().padding(8)
                                }
                            }
                            .frame(width: 120, height: 100)
                            Text(names[id] ?? id).font(.system(size: 12, weight: .bold))
                            HStack(spacing: 5) {
                                Button(pet.isOut(id) ? "Put away" : "Put out") { pet.toggleHome(id) }
                                if ["fountain", "feeder", "tank", "plant", "grass", "trash"].contains(id) && pet.isOut(id) {
                                    Button { pet.visitHome(id) } label: { Image(systemName: "play.fill") }.help("Send her to it now")
                                }
                            }
                            .font(.system(size: 11))
                        }
                    }
                }
                Text("Drag anything that's out to move it. The cat tree and the stool are hers to climb; an older cat needs the stool to reach the high windows.")
                    .font(.system(size: 11)).opacity(0.7).fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 680)
            VStack(spacing: 12) {
                Card(title: "Wardrobe", icon: "tshirt.fill") {
                    let wear = ["collar", "bandana", "bow", "hat"].filter { pet.owns($0) }
                    if wear.isEmpty { Text("The shop's Wardrobe tab has a collar and bell, a bow, a bandana and a hat.").font(.system(size: 12)).opacity(0.75) }
                    ForEach(wear, id: \.self) { id in
                        let on = pet.wearHead == id || pet.wearNeck == id
                        Button { pet.wear(id) } label: {
                            HStack {
                                if let img = SpriteLibrary.shared?.propImage(id) { Image(nsImage: img).resizable().scaledToFit().frame(width: 30, height: 30) }
                                Text(Economy.item(id)?.name ?? id)
                                Spacer()
                                Text(on ? "Wearing" : "Put on").font(.system(size: 10, weight: .bold))
                            }
                        }
                        .buttonStyle(BoardPegStyle(on: on))
                    }
                }
                Card(title: "Shop", icon: "bag.fill") {
                    Text("\(pet.economy.fish) fish").font(.system(size: 22, weight: .heavy))
                    Button("Open Junior's") { pet.toggleShop() }
                }
                Spacer(minLength: 0)
            }
            .frame(width: 260)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - the Household page

private struct HouseholdPage: View {
    @ObservedObject var pet: PetController
    @State private var selected = Household.kici

    var body: some View {
        let h = pet.household
        let cats = pet.knownCats
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 12) {
                Card(title: "The cats", icon: "pawprint.fill") {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(70), spacing: 4), count: 4), spacing: 6) {
                        ForEach(cats, id: \.self) { c in
                            Button { selected = c } label: {
                                VStack(spacing: 2) {
                                    ZStack(alignment: .topTrailing) {
                                        Circle().fill(selected == c ? Board.lilac : Board.woodLight)
                                            .overlay(Circle().strokeBorder(Board.ink, lineWidth: selected == c ? 2.4 : 1.2))
                                        if let img = c == Household.kici ? pet.portrait() : pet.guestPortrait(c) {
                                            Image(nsImage: img).resizable().scaledToFill().frame(width: 64, height: 64).offset(y: 8)
                                                .frame(width: 46, height: 46).clipShape(Circle())
                                        }
                                        if h.lives(c) { Image(systemName: "house.fill").font(.system(size: 8)).padding(3).background(Circle().fill(Board.pink)) }
                                    }
                                    .frame(width: 46, height: 46)
                                    Text(c).font(.system(size: 10, weight: .bold)).lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    HStack {
                        Stepper(value: Binding(get: { h.visibleLimit }, set: { pet.setVisibleLimit($0) }), in: 0...8) {
                            Text("Out at once: \(h.visibleLimit) besides kici").font(.system(size: 11))
                        }
                        .help("How many of the cats who live here are out on the screen at a time; the rest are elsewhere in the house")
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: 330)
            catCard(selected, h).frame(width: 520)
            VStack(spacing: 12) {
                matrix("Familiarity", cats, h, icon: "hands.sparkles.fill") { a, b in h.familiarity(a, b) } colour: { v in
                    Board.lilac.opacity(0.15 + 0.85 * v) }
                matrix("Affinity (row's feeling for column)", cats, h, icon: "heart.fill") { a, b in h.affinity(a, toward: b) ?? 0 } colour: { v in
                    v >= 0 ? Color(red: 0.55, green: 0.85, blue: 0.7).opacity(0.15 + 0.85 * v) : Board.pink.opacity(0.15 + 0.85 * -v) }
                Spacer(minLength: 0)
            }
            .frame(width: 560)
            Spacer(minLength: 0)
        }
    }

    private func catCard(_ c: String, _ h: Household) -> some View {
        let m = pet.guestMind(c) ?? Mind()
        let editable = c == Household.kici || h.residents.contains(c)
        return VStack(spacing: 12) {
            Card(title: c + (h.lives(c) ? " · lives here" : " · visitor"), icon: h.lives(c) ? "house.fill" : "figure.walk") {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(Mind.traitCatalog + Mind.socialCatalog, id: \.id) { t in
                        VStack(alignment: .leading, spacing: 1) {
                            HStack { Text(t.name).font(.system(size: 10, weight: .bold)); Spacer(); Text("\(Int(m.trait(t.id) * 100))").font(.system(size: 9, weight: .heavy)).monospacedDigit() }
                            if editable {
                                Slider(value: Binding(get: { m.trait(t.id) }, set: { pet.setTrait(t.id, $0, of: c) }), in: 0...1).controlSize(.mini)
                            } else {
                                GeometryReader { g in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Board.cream).overlay(Capsule().strokeBorder(Board.ink, lineWidth: 1))
                                        Capsule().fill(Board.lilac).frame(width: max(6, g.size.width * m.trait(t.id)))
                                    }
                                }.frame(height: 7)
                            }
                        }
                        .help(t.does)
                    }
                }
            }
            Card(title: "How \(c) gets on", icon: "person.2.fill") {
                ForEach(h.everyone.filter { $0 != c }, id: \.self) { o in
                    HStack(spacing: 8) {
                        Text(o).font(.system(size: 11, weight: .bold)).frame(width: 74, alignment: .leading)
                        bar(h.familiarity(c, o), Board.lilac).frame(width: 90).help("Familiarity \(Int(h.familiarity(c, o) * 100))%")
                        Text(label(h.relation(c, o), c)).font(.system(size: 10)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if !h.lives(c) {
                    Divider()
                    Text("To move in, \(c) needs \(Int(Household.moveInFamiliarity * 100))% familiarity with every cat who lives here:").font(.system(size: 11))
                    ForEach(h.moveInChecks(c), id: \.resident) { ch in
                        HStack {
                            Image(systemName: ch.ok ? "checkmark.circle.fill" : "circle")
                            Text(ch.resident).font(.system(size: 11, weight: .semibold))
                            bar(ch.familiarity, ch.ok ? Board.lilac : Board.pink).frame(width: 110)
                            Text("\(Int(ch.familiarity * 100))%").font(.system(size: 10)).monospacedDigit()
                        }
                    }
                    Button { pet.inviteToLive(c) } label: { Label("Invite to live here", systemImage: "house.fill") }
                        .buttonStyle(BoardPegStyle(on: h.canMoveIn(c)))
                        .disabled(!h.canMoveIn(c))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func label(_ r: Household.Relation, _ me: String) -> String {
        switch r {
        case .friends: return "friends"
        case .neutral: return "rub along"
        case .rivals: return "can't stand each other"
        case .oneSided(let liker): return liker == me ? "keen (it isn't returned)" : "would rather not (the other's keen)"
        }
    }

    private func bar(_ v: Double, _ tint: Color) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Board.cream).overlay(Capsule().strokeBorder(Board.ink, lineWidth: 1))
                Capsule().fill(tint).frame(width: max(6, g.size.width * min(1, max(0, v))))
            }
        }.frame(height: 8)
    }

    private func matrix(_ title: String, _ cats: [String], _ h: Household, icon: String, value: @escaping (String, String) -> Double,
                        colour: @escaping (Double) -> Color) -> some View {
        let n = min(cats.count, 12)
        let shown = Array(cats.prefix(n))
        return Card(title: title, icon: icon) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 2) {
                    Text("").frame(width: 70)
                    ForEach(shown, id: \.self) { c in Text(String(c.prefix(3))).font(.system(size: 8, weight: .bold)).frame(width: 34) }
                }
                ForEach(shown, id: \.self) { a in
                    HStack(spacing: 2) {
                        Text(a).font(.system(size: 9, weight: .bold)).frame(width: 70, alignment: .leading).lineLimit(1)
                        ForEach(shown, id: \.self) { b in
                            let v = a == b ? 0 : value(a, b)
                            RoundedRectangle(cornerRadius: 4).fill(a == b ? Board.ink.opacity(0.08) : colour(v))
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Board.ink.opacity(0.25), lineWidth: 0.6))
                                .frame(width: 34, height: 18)
                                .help(a == b ? a : "\(a) → \(b): \(Int((v * 100).rounded()))")
                        }
                    }
                }
            }
        }
    }
}
