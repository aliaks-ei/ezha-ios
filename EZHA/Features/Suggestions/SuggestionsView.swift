import EZHAKit
import PhotosUI
import SwiftUI

/// AI meal ideas that fit the remaining macros of the selected day.
/// Cook suggests ideas to make; Eat out picks dishes from restaurant menu photos.
struct SuggestionsView: View {
  @Environment(AppModel.self) private var appModel
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var mealType = SuggestionRules.MealType.meal
  @State private var prepMinutes = SuggestionRules.defaultPrepMinutes
  @State private var notes = ""
  @State private var suggestions: [MealSuggestion] = []
  @State private var remainingAtRequest = MacroTotals.zero
  @State private var isLoading = false
  @State private var errorMessage: String?
  @State private var refreshedAt = Date.now
  @State private var hasRequested = false
  @State private var consentAction: (() -> Void)?
  @State private var mode: SuggestionRules.Mode
  @State private var menu: MenuSuggestionsModel
  @State private var isPhotosPresented = false
  @State private var photoItems: [PhotosPickerItem] = []
  @State private var isCameraPresented = false
  @State private var isScannerPresented = false

  init(mode: SuggestionRules.Mode = .cook, menu: MenuSuggestionsModel = MenuSuggestionsModel()) {
    _mode = State(initialValue: mode)
    _menu = State(initialValue: menu)
  }

  private var date: DateKey { appModel.selectedDate }
  private var bundle: DayBundle? { appModel.dayStore.merged(date) }
  private var remaining: MacroTotals? {
    bundle.map { Macros.remaining(goals: $0.goals, totals: $0.totals) }
  }
  private var resultAnimation: Animation {
    reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.4)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          modePicker
          header
          if let hint = bundle.flatMap({ SuggestionRules.targetsHint(goals: $0.goals) }) {
            Label(hint, systemImage: "info.circle")
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
          form
          if mode == .cook {
            actions
            errorLabel(errorMessage)
            results
          } else {
            menuActions
            errorLabel(menu.errorMessage)
            menuResults
          }
        }
        .padding()
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity)
      }
      .scrollDismissesKeyboard(.interactively)
      .background(Color.canvas)
      .navigationTitle("Suggestions")
      .navigationSubtitle(date.label(today: appModel.today))
      .task(id: date) {
        await appModel.dayStore.load(date)
        refreshedAt = .now
      }
      .onChange(of: date) {
        hasRequested = false
        suggestions = []
        errorMessage = nil
        menu.resetResults()
      }
      .photosPicker(
        isPresented: $isPhotosPresented, selection: $photoItems,
        maxSelectionCount: max(menu.pagesLeft, 1), matching: .images
      )
      .onChange(of: photoItems) { _, items in
        guard !items.isEmpty else { return }
        photoItems = []
        Task {
          for item in items {
            if let data = try? await item.loadTransferable(type: Data.self) {
              await menu.add(data)
            }
          }
        }
      }
      .fullScreenCover(isPresented: $isCameraPresented) {
        CameraPicker { data in Task { await menu.add(data) } }
          .ignoresSafeArea()
      }
      .fullScreenCover(isPresented: $isScannerPresented) {
        DocumentScanner(maxPages: menu.pagesLeft) { data in Task { await menu.add(data) } }
          .ignoresSafeArea()
      }
      .aiConsentAlert($consentAction)
    }
  }

  private var modePicker: some View {
    Picker("Where you'll eat", selection: $mode) {
      Text("Cook").tag(SuggestionRules.Mode.cook)
      Text("Eat out").tag(SuggestionRules.Mode.eatOut)
    }
    .pickerStyle(.segmented)
    .accessibilityIdentifier("suggestionsMode")
  }

  @ViewBuilder
  private func errorLabel(_ message: String?) -> some View {
    if let message {
      Label(message, systemImage: "exclamationmark.triangle.fill")
        .foregroundStyle(Color.danger)
        .font(.subheadline)
        .accessibilityIdentifier("suggestionsError")
    }
  }

  // MARK: Header

  private var header: some View {
    VStack(alignment: .leading, spacing: 8) {
      let header = HStack {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
          Text("as of \(refreshedAt, format: .relative(presentation: .named))")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        Button {
          Task {
            await appModel.dayStore.load(date, force: true)
            refreshedAt = .now
          }
        } label: {
          Image(systemName: "arrow.clockwise").frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel("Refresh")
      }
      if dynamicTypeSize.isAccessibilitySize {
        Text("Remaining").font(.headline)
        header
      } else {
        HStack {
          Text("Remaining").font(.headline)
          Spacer()
          header
        }
      }
      let values = remaining ?? .zero
      let tiles = Group {
        StatTile(title: "kcal", value: values.calories, color: .brandPrimary)
        StatTile(title: "Protein", value: values.protein, unit: "g", color: .brandSecondary)
        StatTile(title: "Carbs", value: values.carbs, unit: "g", color: .brandAccent)
        StatTile(title: "Fat", value: values.fat, unit: "g", color: .brandPrimary)
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) { tiles }
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) { tiles }
      }
      .redacted(reason: remaining == nil ? .placeholder : [])
    }
  }

  // MARK: Form

  private var form: some View {
    VStack(alignment: .leading, spacing: 14) {
      Picker("Meal type", selection: $mealType) {
        ForEach(SuggestionRules.MealType.allCases) { type in
          Text(type == .meal ? "Meal" : "Snack").tag(type)
        }
      }
      .pickerStyle(.segmented)
      if mode == .cook {
        prepRow
      } else {
        MenuPagesRow(model: menu, pick: pickMenuPage)
      }
      VStack(alignment: .leading, spacing: 6) {
        Text("Preferences (optional)").font(.subheadline.weight(.medium))
        TextField("Preferences (optional)", text: $notes, axis: .vertical)
          .lineLimit(1...4)
          .frame(minHeight: 44)
          .accessibilityLabel("Preferences (optional)")
          .accessibilityIdentifier("suggestionPreferences")
        Text("For example, no peanuts or dairy-free.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 8)
  }

  private var prepRow: some View {
    let layout =
      dynamicTypeSize >= .xLarge
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(spacing: 8))
    return layout {
      Text("Max prep")
      if dynamicTypeSize < .xLarge { Spacer(minLength: 0) }
      AmountStepper(
        accessibilityName: String(localized: "Max prep"),
        canDecrease: prepMinutes > 5,
        canIncrease: prepMinutes < SuggestionRules.prepRange.upperBound,
        decrease: { prepMinutes = max(5, prepMinutes - 5) },
        increase: { prepMinutes = SuggestionRules.clampPrep(prepMinutes + 5) }
      ) {
        HStack(spacing: 4) {
          TextField("Minutes", value: $prepMinutes, format: .number)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(minWidth: 44, maxWidth: dynamicTypeSize >= .xxLarge ? 110 : 64, minHeight: 44)
            .accessibilityIdentifier("prepMinutes")
          Text("min").foregroundStyle(.secondary).fixedSize()
        }
        .padding(.horizontal, 8)
      }
    }
    .onChange(of: prepMinutes) { _, value in
      let clamped = SuggestionRules.clampPrep(value)
      if clamped != value { prepMinutes = clamped }
    }
  }

  private var actions: some View {
    HStack(spacing: 12) {
      Button {
        request(variation: nil)
      } label: {
        Label("Get suggestions", systemImage: "sparkles")
          .font(.headline)
          .frame(maxWidth: .infinity, minHeight: 36)
      }
      .buttonStyle(.glassProminent)
      .controlSize(.large)
      .disabled(isLoading || remaining == nil)
      .accessibilityIdentifier("getSuggestions")

      if !suggestions.isEmpty {
        Menu {
          Button("Other options", systemImage: "shuffle") {
            request(variation: SuggestionRules.differentOptions)
          }
          Button("Regenerate by ingredients", systemImage: "carrot") {
            request(variation: SuggestionRules.adjustIngredientsNote(notes))
          }
          .disabled(notes.trimmingCharacters(in: .whitespaces).isEmpty)
          Button("Regenerate by time", systemImage: "timer") {
            request(variation: SuggestionRules.adjustPrepNote(prepMinutes))
          }
        } label: {
          Label("More", systemImage: "ellipsis")
            .frame(minHeight: 36)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        .disabled(isLoading)
      }
    }
  }

  // MARK: Results

  @ViewBuilder
  private var results: some View {
    if isLoading {
      ForEach(0..<3, id: \.self) { _ in
        SuggestionCard(suggestion: PreviewData.suggestions[0], remaining: .example, onLog: {})
          .redacted(reason: .placeholder)
          .shimmerBorder(true)
      }
      .accessibilityLabel("Loading suggestions")
    } else if suggestions.isEmpty {
      if hasRequested && errorMessage == nil {
        Text("No ideas this time. Adjust your preferences or try again.")
          .font(.subheadline)
          .accessibilityIdentifier("suggestionsEmpty")
      }
      howItWorks
    } else {
      ForEach(suggestions) { suggestion in
        SuggestionCard(suggestion: suggestion, remaining: remainingAtRequest) {
          logThis(suggestion)
        }
        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
        .scrollTransition { content, phase in
          content
            .scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.95)
            .opacity(phase.isIdentity ? 1 : 0.6)
        }
      }
    }
  }

  // MARK: Eat out

  private var menuActions: some View {
    HStack(spacing: 12) {
      Button {
        requestMenu(variation: nil)
      } label: {
        Label("Get suggestions", systemImage: "sparkles")
          .font(.headline)
          .frame(maxWidth: .infinity, minHeight: 36)
      }
      .buttonStyle(.glassProminent)
      .controlSize(.large)
      .disabled(menu.isLoading || menu.pages.isEmpty || remaining == nil)
      .accessibilityIdentifier("getMenuSuggestions")

      if !menu.suggestions.isEmpty {
        Menu {
          Button("Other options", systemImage: "shuffle") {
            requestMenu(variation: SuggestionRules.differentOptions)
          }
          Button("Regenerate by ingredients", systemImage: "carrot") {
            requestMenu(variation: SuggestionRules.adjustIngredientsNote(notes))
          }
          .disabled(notes.trimmingCharacters(in: .whitespaces).isEmpty)
        } label: {
          Label("More", systemImage: "ellipsis")
            .frame(minHeight: 36)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        .disabled(menu.isLoading || menu.pages.isEmpty)
      }
    }
  }

  @ViewBuilder
  private var menuResults: some View {
    if menu.isLoading {
      VStack(spacing: 0) {
        ForEach(PreviewData.menuSuggestions.prefix(SuggestionRules.menuCount)) { dish in
          MenuDishRow(suggestion: dish, impact: "Leaves 170 kcal · Protein goal reached") {}
          if dish.id != PreviewData.menuSuggestions.last?.id { Divider() }
        }
      }
      .padding(.horizontal)
      .background(Color.surface, in: .rect(cornerRadius: 20, style: .continuous))
      .redacted(reason: .placeholder)
      .shimmerBorder(true)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Loading suggestions")
    } else if menu.suggestions.isEmpty {
      menuHowItWorks
    } else {
      let goals = bundle?.goals ?? .zero
      let left = remaining ?? .zero
      VStack(spacing: 0) {
        ForEach(menu.suggestions) { dish in
          MenuDishRow(
            suggestion: dish,
            impact: SuggestionRules.impactLine(dish.macros, remaining: left, goals: goals)
          ) {
            logDish(dish)
          }
          if dish.id != menu.suggestions.last?.id { Divider() }
        }
      }
      .padding(.horizontal)
      .background(Color.surface, in: .rect(cornerRadius: 20, style: .continuous))
      .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("menuSuggestions")
    }
  }

  private var menuHowItWorks: some View {
    DisclosureGroup("How it works") {
      Text(
        "Add photos of the menu. We read the dishes and pick five that fit your remaining calories and macros. Under each dish you see what it leaves for the day. Tap + to log one."
      )
      .font(.subheadline)
      .foregroundStyle(.secondary)
      .padding(.top, 8)
    }
    .accessibilityIdentifier("menuSuggestionsHelp")
    .padding(.vertical, 8)
  }

  private func pickMenuPage(_ source: MenuPageSource) {
    switch source {
    case .scan: isScannerPresented = true
    case .camera: isCameraPresented = true
    case .photos: isPhotosPresented = true
    }
  }

  private func requestMenu(variation: String?) {
    let action = {
      guard let remaining else { return }
      Task {
        await menu.fetch(
          client: appModel.clients.ai, remaining: remaining, mealType: mealType,
          preferences: notes, variation: variation, animation: resultAnimation)
      }
    }
    if appModel.isAIConsentGiven { action() } else { consentAction = action }
  }

  private func logDish(_ dish: MealSuggestion) {
    appModel.loggerPrefill = SuggestionRules.menuLoggerText(for: dish)
    appModel.isLoggerRequested = true
  }

  private var howItWorks: some View {
    DisclosureGroup("How it works") {
      Text(
        "We use your remaining calories and macros to suggest meals or snacks. Pick your prep time and preferences, then log an idea to estimate it in the logger."
      )
      .font(.subheadline)
      .foregroundStyle(.secondary)
      .padding(.top, 8)
    }
    .accessibilityIdentifier("suggestionsHelp")
    .padding(.vertical, 8)
  }

  private func request(variation: String?) {
    let action = {
      Task { await fetch(variation: variation) }
      return
    }
    if appModel.isAIConsentGiven { action() } else { consentAction = action }
  }

  private func fetch(variation: String?) async {
    guard let remaining else { return }
    isLoading = true
    hasRequested = true
    errorMessage = nil
    defer { isLoading = false }
    do {
      let history = appModel.suggestionHistory
      let result = try await appModel.clients.ai.suggestions(
        SuggestionsRequest(
          remaining: remaining, mealType: mealType,
          maxPrepMinutes: SuggestionRules.clampPrep(prepMinutes), ingredientNotes: notes,
          variationNote: variation, avoidTitles: history.recentTitles(),
          localHour: date == appModel.today
            ? Calendar.current.component(.hour, from: .now) : nil))
      history.record(result)
      remainingAtRequest = remaining
      withAnimation(resultAnimation) {
        suggestions = result
      }
    } catch {
      errorMessage = LoggerModel.message(for: error)
    }
  }

  private func logThis(_ suggestion: MealSuggestion) {
    appModel.loggerPrefill = SuggestionRules.loggerText(for: suggestion)
    appModel.isLoggerRequested = true
  }
}

/// A compact remaining value: "1,460 kcal".
private struct StatTile: View {
  var title: LocalizedStringKey
  var value: Double
  var unit: LocalizedStringKey?
  var color: Color

  var body: some View {
    VStack(spacing: 2) {
      HStack(alignment: .firstTextBaseline, spacing: 1) {
        Text(value, format: .number.precision(.fractionLength(0)))
          .font(.title3.weight(.bold))
          .fontDesign(.rounded)
          .monospacedDigit()
          .foregroundStyle(Color.primary)
          .contentTransition(.numericText(value: value))
          .fixedSize()
        if let unit { Text(unit).font(.caption).foregroundStyle(.secondary) }
      }
      Text(title)
        .font(.caption)
        .foregroundStyle(color)
    }
    .frame(maxWidth: .infinity, minHeight: 56)
    .background(Color.surface, in: .rect(cornerRadius: 14, style: .continuous))
    .accessibilityElement(children: .combine)
  }
}

/// Title, kcal, description, macros, warning, notes, and "Log this".
private struct SuggestionCard: View {
  var suggestion: MealSuggestion
  var remaining: MacroTotals
  var onLog: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        Text(suggestion.title).font(.headline)
        Spacer()
        KcalText(value: suggestion.calories.rounded())
          .font(.subheadline.weight(.semibold))
          .padding(.horizontal, 10)
          .padding(.vertical, 4)
          .background(Color.brandPrimary.opacity(0.15), in: .capsule)
      }
      Text(suggestion.description).font(.subheadline)
      MacroLine(macros: suggestion.macros.rounded)
        .font(.subheadline)
        .foregroundStyle(.secondary)
      if let warning = SuggestionRules.exceedWarning(suggestion.macros, remaining: remaining) {
        VStack(alignment: .leading, spacing: 2) {
          Text(warning).foregroundStyle(.secondary)
          Text(SuggestionRules.hint).foregroundStyle(.secondary)
        }
        .font(.footnote)
      }
      if let notes = suggestion.notes, !notes.isEmpty {
        Text(notes).font(.footnote).foregroundStyle(.secondary)
      }
      Button("Log this", systemImage: "plus.circle", action: onLog)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .accessibilityLabel("Log \(suggestion.title)")
    }
    .padding()
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.surface, in: .rect(cornerRadius: 20, style: .continuous))
  }
}

#Preview {
  SuggestionsView()
    .environment(AppModel(clients: .preview, inMemory: true))
}
