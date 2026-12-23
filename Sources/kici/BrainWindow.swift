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

/// The Brain window: how this kici has developed, and every dial for testing.
final class BrainWindowController {
    private var window: NSWindow?

    func show(pet: PetController) {
        if window == nil {
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 460, height: 640),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "kici's brain"
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: BrainView(pet: pet))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct BrainView: View {
    @ObservedObject var pet: PetController
    @State private var pinAge = false

    var body: some View {
        let mind = pet.mind
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // age
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(pet.activeCat), age \(mind.age)").font(.title2.bold())
                        Text(mind.stage.rawValue.capitalized).font(.title3).foregroundStyle(.secondary)
                        Spacer()
                        Button("Reset brain") { pet.resetMind(); pinAge = false }
                    }
                    Text("Her age is how much of her mind has developed: \(mind.developed) so far (traits that have moved, things learned, cats met). Kitten below \(Mind.adultAt), senior from \(Mind.seniorAt).")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Toggle("Pin age for testing", isOn: Binding(get: { mind.ageOverride != nil }, set: { on in
                            pet.setAgeOverride(on ? mind.age : nil) }))
                        if let a = mind.ageOverride {
                            Stepper("\(a)", value: Binding(get: { a }, set: { pet.setAgeOverride(max(0, $0)) }), in: 0...60)
                            Button("Kitten") { pet.setAgeOverride(0) }
                            Button("Adult") { pet.setAgeOverride(Mind.adultAt + 6) }
                            Button("Senior") { pet.setAgeOverride(Mind.seniorAt + 2) }
                        }
                    }
                    .controlSize(.small)
                    Toggle("Test mode", isOn: Binding(get: { pet.testMode }, set: { pet.setTestMode($0) }))
                        .help("Nothing you change is saved, and switching it off puts everything back as it was")
                    if pet.testMode {
                        Text("Test mode: nothing is being saved. Switch it off to put everything back.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    if pet.playableCats.count > 1 {
                        HStack {
                            Text("Playing as")
                            Picker("", selection: Binding(get: { pet.activeCat }, set: { pet.play(as: $0) })) {
                                ForEach(pet.playableCats, id: \.self) { Text($0).tag($0) }
                            }.frame(width: 140)
                            Spacer()
                        }
                    }
                }

                // state
                section("Right now") {
                    slider("Hunger", pet.metrics.hunger) { pet.setHunger($0) }
                    slider("Engagement", pet.metrics.engagement) { pet.setEngagement($0) }
                    row("Mood", pet.crossReason ?? "Fine")
                    row("Litter tray", pet.metrics.protestPile ? "Protest beside it" : "\(pet.metrics.litterCount) to scoop")
                }

                // the world
                section("The world (changes every 2 hours)") {
                    HStack {
                        Picker("", selection: Binding(get: { pet.clock.night }, set: { pet.setWorld(night: $0, held: true) })) {
                            Text("Day").tag(false); Text("Night").tag(true)
                        }.pickerStyle(.segmented).frame(width: 130)
                        Picker("", selection: Binding(get: { pet.clock.weather }, set: { pet.setWorld(weather: $0, held: true) })) {
                            ForEach(WorldClock.Weather.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                        }.frame(width: 110)
                        Spacer()
                    }
                    HStack {
                        Toggle("Hold", isOn: Binding(get: { pet.clock.held }, set: { pet.setWorld(held: $0) }))
                            .help("Stop it changing on its own")
                        Button("Roll now") { pet.rollWorld() }
                        Spacer()
                        Text(pet.clock.label).foregroundStyle(.secondary)
                    }
                    .controlSize(.small)
                }

                // traits
                section(mind.isFixed ? "Traits (fixed from birth)" : "Traits") {
                    ForEach(Mind.traitCatalog, id: \.id) { t in
                        VStack(alignment: .leading, spacing: 1) {
                            HStack {
                                Text(t.name)
                                if abs(mind.trait(t.id) - 0.5) >= 0.1 {
                                    Image(systemName: "circle.fill").font(.system(size: 5)).foregroundStyle(.tint)
                                        .help("Counts toward her age")
                                }
                                Spacer()
                                Text(String(format: "%.2f", mind.trait(t.id))).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Slider(value: Binding(get: { mind.trait(t.id) }, set: { pet.setTrait(t.id, $0) }), in: 0...1)
                                .disabled(mind.isFixed)
                            HStack {
                                Text(t.low); Spacer(); Text(t.high)
                            }.font(.caption2).foregroundStyle(.secondary)
                        }
                        .help(t.does)
                    }
                }

                // learned
                section("Learned") {
                    ForEach(Mind.learnedCatalog, id: \.id) { l in
                        Toggle(l.name, isOn: Binding(get: { mind.knows(l.id) }, set: { pet.setLearned(l.id, $0) }))
                            .help(l.how)
                    }
                }

                // picked up from guests
                let habits = mind.learned.keys.filter { $0.hasPrefix("habit_") }.sorted()
                if !habits.isEmpty {
                    section("Picked up from guests") {
                        ForEach(habits, id: \.self) { h in
                            let name = String(h.dropFirst(6))
                            row(name, GuestCat.named(name)?.blurb ?? "")
                        }
                    }
                }

                // friends
                section("Fish and the shop") {
                    HStack {
                        Stepper("\(pet.economy.fish) fish", value: Binding(get: { pet.economy.fish }, set: { pet.setFish($0) }), in: 0...9999, step: 5)
                        Spacer()
                        Toggle("Everything unlocked", isOn: Binding(get: { pet.economy.everythingUnlocked }, set: { pet.setEverythingUnlocked($0) }))
                            .help("Testing: every guest can visit, nothing costs anything")
                    }
                    row("She fancies", "\(pet.economy.craving) treats today")
                }

                section("Cats she knows") {
                    ForEach(pet.guestNames, id: \.self) { name in
                        let f = mind.friendships[name] ?? 0
                        HStack {
                            Image(systemName: pet.guestUnlocked(name) ? "checkmark.circle" : "lock")
                                .foregroundStyle(.secondary).frame(width: 14)
                                .help(pet.guestUnlocked(name) ? "Can come to visit" : "Needs a calling card from the shop")
                            Text(name).frame(width: 78, alignment: .leading)
                                .help(GuestCat.named(name)?.blurb ?? "")
                            Slider(value: Binding(get: { f }, set: { pet.setFriendship(name, $0) }), in: 0...1)
                            Text(GuestCat.level(f)).font(.caption).foregroundStyle(.secondary).frame(width: 82, alignment: .trailing)
                            Button { pet.summon(name) } label: { Image(systemName: "play.fill") }
                                .buttonStyle(.borderless).help("Bring \(name) in now")
                        }
                    }
                }

                // behaviours
                let rows = pet.behaviourRows
                ForEach(Array(Set(rows.map(\.group))).sorted(), id: \.self) { g in
                    section(g) {
                        ForEach(rows.filter { $0.group == g }) { r in
                            HStack {
                                if let on = r.isOn { Toggle(r.title, isOn: on) } else { Text(r.title) }
                                Spacer()
                                if let c = r.chance {
                                    Slider(value: c, in: 0...1).frame(width: 80)
                                        .help("How likely she is to bother, each time")
                                    Text("\(Int((c.wrappedValue * 100).rounded()))%").monospacedDigit().frame(width: 34, alignment: .trailing)
                                }
                                if let run = r.run {
                                    Button(action: run) { Image(systemName: "play.fill") }
                                        .buttonStyle(.borderless).help("Now")
                                }
                            }
                            .help(r.help)
                        }
                    }
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .padding(18)
        }
        .frame(minWidth: 420, minHeight: 420)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.headline)
            content()
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack { Text(label); Spacer(); Text(value).foregroundStyle(.secondary) }
    }

    private func slider(_ label: String, _ value: Double, set: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(label).frame(width: 90, alignment: .leading)
            Slider(value: Binding(get: { value }, set: set), in: 0...1)
            Text(String(format: "%.2f", value)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}
