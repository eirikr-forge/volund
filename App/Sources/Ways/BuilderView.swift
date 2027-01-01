import AppLogic
import Core
import SwiftUI

/// Writing one of the user's own workouts. A name and every dose are there from the start, so all it takes is a tap for each
/// exercise.
struct BuilderPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isPicking = false
    @State private var isDeleting = false
    /// The exercise whose dose is open.
    @State private var open: String?

    var body: some View {
        if case .build(let draft) = model.waysPage, let record = model.state?.record, let engine = model.engine {
            let check = draft.check(for: record, engine: engine, now: .now, timeZone: .current)
            StepScreen(label: "Your own workouts", title: draft.isNew ? "Build a workout" : "Change the workout", detail: detail(draft, check)) {
                TextField("Name", text: Binding { draft.name } set: { name in set { $0.name = name } }, prompt: Text("Name").foregroundStyle(ColorToken.textQuiet.color))
                    .font(TypeRole.body.font)
                    .foregroundStyle(ColorToken.text.color)
                    .submitLabel(.done)
                    .padding(.horizontal, Spacing.regular)
                    .frame(minHeight: Spacing.tapTarget + Spacing.small)
                    .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
                    .accessibilityLabel("Name of the workout")
                ChoiceList {
                    ForEach(draft.entries, id: \.exerciseID) { entry in
                        EntryCard(
                            entry: entry, exercise: engine.library[entry.exerciseID], number: draft.place(of: entry.exerciseID) ?? 1, count: draft.entries.count,
                            swap: check.swaps[entry.exerciseID], isOpen: open == entry.exerciseID, toggle: { open = open == entry.exerciseID ? nil : entry.exerciseID }, set: set)
                    }
                    ForgedRow(symbol: "plus", title: draft.entries.isEmpty ? "Choose exercises" : "Add or remove exercises") { isPicking = true }
                }
                ForEach(check.notes, id: \.self) { NoteCard(symbol: "info.circle.fill", tint: .steel, title: "Today", text: $0) }
                if !draft.entries.isEmpty {
                    SwitchRow(
                        symbol: "flame.fill", title: "Warm-up", detail: check.needsWarmUp ? "Always there with jumps or rope" : "About three minutes, chosen for you",
                        isOn: draft.hasWarmUp || check.needsWarmUp) { isOn in set { $0.hasWarmUp = isOn } }
                        .disabled(check.needsWarmUp)
                }
                // At the largest text the foot has room for two buttons, or nothing is left to scroll.
                if typeSize.isAccessibilitySize, !draft.entries.isEmpty { saveButton(draft, check) }
                if !draft.isNew { QuietButton(title: "Delete this workout") { isDeleting = true } }
            } footer: {
                if draft.entries.isEmpty {
                    MainButton(title: "Choose exercises") { isPicking = true }
                } else {
                    MainButton(title: "Save and start") { model.save(draft, starts: true) }.disabled(check.problem != nil)
                }
                HStack(spacing: Spacing.small) {
                    QuietButton(title: draft.entries.isEmpty ? "Back" : "Don’t save") { model.waysPage = .all }
                    if !typeSize.isAccessibilitySize, !draft.entries.isEmpty { saveButton(draft, check) }
                }
            }
            .sheet(isPresented: $isPicking) { ExercisePicker() }
            .confirmationDialog("Delete “\(draft.name)”?", isPresented: $isDeleting, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { model.deleteWorkout(draft.workout.id) }
                Button("Keep it", role: .cancel) {}
            } message: {
                Text("Sessions you did with it stay in your history.")
            }
            .onAppear { if draft.isNew, draft.entries.isEmpty { isPicking = true } }
        }
    }

    private func saveButton(_ draft: WorkoutDraft, _ check: WorkoutCheck) -> some View {
        QuietButton(title: "Save for later") { model.save(draft, starts: false) }.disabled(check.problem != nil)
    }

    private func detail(_ draft: WorkoutDraft, _ check: WorkoutCheck) -> String {
        if let time = check.time { return "\(time) in all, rests included." }
        return draft.entries.isEmpty ? "Tap the exercises you want. The doses are filled in for you." : check.problem.map { "\($0)." } ?? "Nothing of it is possible today."
    }

    private func set(_ change: (inout WorkoutDraft) -> Void) { model.change(change) }
}

/// One exercise of the workout. Closed, it says the dose; open, it changes it and its place.
private struct EntryCard: View {
    let entry: OwnWorkout.Entry
    let exercise: Exercise?
    let number: Int
    let count: Int
    let swap: String?
    let isOpen: Bool
    let toggle: () -> Void
    let set: ((inout WorkoutDraft) -> Void) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let (id, unit, range) = (entry.exerciseID, entry.dose.unit, OwnWorkout.amounts(entry.dose.unit))
        let amount = WorkoutDraft.words(entry.dose.amount, unit, eachSide: exercise?.unilateral == true)
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Button {
                HapticPlayer.shared.play(.tap)
                toggle()
            } label: {
                HStack(spacing: Spacing.medium) {
                    if typeSize.isAccessibilitySize { Text("\(number)").role(.bodyStrong, .textQuiet).frame(minWidth: 20) } else { RowPictureView(picture: .exercise(id)) }
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Text(exercise?.name ?? id).role(.bodyStrong)
                        Text("\(entry.dose.sets) × \(amount)").role(.small, .textQuiet)
                        if let swap { Text(swap).role(.small, .textQuiet) }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(ColorToken.actionText.color)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .frame(minHeight: Spacing.tapTarget)
                .contentShape(.rect)
            }
            .buttonStyle(PressedStyle())
            .accessibilityElement(children: .combine)
            .accessibilityHint(isOpen ? "Closes it" : "Changes the dose and the order")
            if isOpen {
                NumberStepper(
                    label: "Sets", words: entry.dose.sets == 1 ? "1 set" : "\(entry.dose.sets) sets",
                    value: Binding { Double(entry.dose.sets) } set: { value in set { $0.set(sets: Int(value), of: id) } },
                    range: Double(OwnWorkout.sets.lowerBound)...Double(OwnWorkout.sets.upperBound), step: 1)
                NumberStepper(
                    label: "Amount", words: amount, value: Binding { Double(entry.dose.amount) } set: { value in set { $0.set(amount: Int(value), of: id) } },
                    range: Double(range.lowerBound)...Double(range.upperBound), step: WorkoutDraft.step(unit))
                HStack(spacing: Spacing.small) {
                    small("arrow.up", "Move up") { set { $0.move(id, up: true) } }.disabled(number == 1)
                    small("arrow.down", "Move down") { set { $0.move(id, up: false) } }.disabled(number == count)
                    small("trash", "Remove") { set { $0.remove(id) } }
                }
            }
        }
        .padding(.horizontal, Spacing.regular)
        .padding(.vertical, Spacing.medium)
        .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
        .animated(.strike, value: isOpen)
    }

    private func small(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> some View { SmallButton(symbol: symbol, name: name, action: action) }
}

private struct SmallButton: View {
    let symbol: String
    let name: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle((isEnabled ? ColorToken.actionText : .edge).color)
                .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget)
                .background(ColorToken.raised.color, in: .rect(cornerRadius: Radius.small))
                .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityLabel(name)
    }
}

/// Every exercise there is, those that are allowed today first. A tap adds one, in the order of the taps, and another takes it out.
private struct ExercisePicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var shelf: ExerciseShelf?
    @State private var part = ExerciseShelf.Part.all
    @State private var search = ""

    var body: some View {
        if case .build(let draft) = model.waysPage {
            ZStack {
                ForgeGround()
                StepScreen(label: "Your own workouts", title: "Choose exercises", detail: "They come in the order of your taps.") {
                    TextField("Search", text: $search, prompt: Text("Search").foregroundStyle(ColorToken.textQuiet.color))
                        .font(TypeRole.body.font)
                        .foregroundStyle(ColorToken.text.color)
                        .submitLabel(.done)
                        .autocorrectionDisabled()
                        .padding(.horizontal, Spacing.regular)
                        .frame(minHeight: Spacing.tapTarget + Spacing.small)
                        .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.control))
                    Chips(all: ExerciseShelf.Part.allCases, chosen: part, title: \.title) { part = $0 }
                    let rows = shelf?.rows(in: part, matching: search) ?? []
                    LazyVStack(spacing: Spacing.small) {
                        ForEach(rows) { row in
                            PickRow(row: row, place: draft.place(of: row.id)) {
                                guard let record = model.state?.record, let engine = model.engine else { return }
                                model.change { $0.toggle(row.id, in: record, engine: engine) }
                            }
                        }
                    }
                    if shelf != nil, rows.isEmpty { Text("Nothing has that name. Try one word, like “squat”.").role(.body, .textQuiet) }
                } footer: {
                    MainButton(title: draft.entries.isEmpty ? "Done" : draft.entries.count == 1 ? "Done · 1 exercise" : "Done · \(draft.entries.count) exercises") { dismiss() }
                        .accessibilityIdentifier("picked")
                }
                .sheetEdge()
            }
            .task { if shelf == nil { shelf = model.shelf(now: .now) } }
        }
    }
}

private struct PickRow: View {
    let row: ExerciseShelf.Row
    /// Counted from 1. Nil when it is not chosen.
    let place: Int?
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            HStack(spacing: Spacing.medium) {
                if !typeSize.isAccessibilitySize { RowPictureView(picture: .exercise(row.id)) }
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text(row.name).role(.bodyStrong)
                    Text(row.detail).role(.small, .textQuiet)
                    if let lock = row.lock { Text(lock).role(.small, .textQuiet) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    if let place {
                        Circle().fill(ColorToken.action.color)
                        Text("\(place)").font(.custom(TypeRole.Face.plainMedium.rawValue, fixedSize: 16)).foregroundStyle(ColorToken.onAction.color)
                    } else {
                        Circle().strokeBorder(ColorToken.edge.color, lineWidth: 1.5)
                        Image(systemName: "plus").font(.system(size: 13, weight: .bold)).foregroundStyle(ColorToken.actionText.color)
                    }
                }
                .frame(width: 30, height: 30)
                .padding(.trailing, Spacing.small)
            }
            .padding(Spacing.small)
            .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget + Spacing.small)
            .background(ColorToken.surface.color, in: .rect(cornerRadius: Radius.card))
            .overlay { if place != nil { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(ColorToken.action.color, lineWidth: 2) } }
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.name)
        .accessibilityValue([place.map { "Number \($0)" }, row.detail, row.lock].compactMap { $0 }.joined(separator: ". "))
        .accessibilityAddTraits(place != nil ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("pick-\(row.id)")
    }
}
