import EZHAKit
import PhotosUI
import SwiftUI

/// The logger sheet for one date.
struct LoggerView: View {
  var date: DateKey
  var drafts: LoggerDraftAccess?
  @Environment(AppModel.self) private var appModel
  @State private var model: LoggerModel?
  @State private var isShortSheet = false

  var body: some View {
    NavigationStack {
      if let model {
        LoggerContent(model: model, isShortSheet: isShortSheet)
      } else {
        ProgressView()
      }
    }
    .onGeometryChange(for: Bool.self) {
      $0.size.height < 700
    } action: {
      isShortSheet = $0
    }
    .task {
      guard model == nil else { return }
      let model = LoggerModel(date: date, appModel: appModel, drafts: drafts)
      await model.restore()
      self.model = model
    }
    // Swipe-down would discard the meal without asking, so it is off while there is input.
    .interactiveDismissDisabled(
      model?.hasInput == true || model?.isSaving == true || model?.isClosing == true
    )
    .onDisappear { model?.stopBackgroundWork() }
  }
}

private struct LoggerContent: View {
  @Bindable var model: LoggerModel
  /// On short screens the summary scrolls with the meal.
  var isShortSheet: Bool
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.colorScheme) private var colorScheme
  @State private var photoItem: PhotosPickerItem?
  @State private var photoTarget = PhotoTarget.food
  @State private var expandedId: UUID?
  @State private var isPhotosPresented = false
  @State private var isCameraPresented = false
  @State private var isScannerPresented = false
  @State private var isLibraryPresented = false
  @State private var consentAction: (() -> Void)?
  @State private var isDiscardConfirmPresented = false
  @State private var isEditingSource = false
  @FocusState private var isTextFocused: Bool
  @State private var isKeyboardVisible = false

  private var scrollSummary: Bool {
    dynamicTypeSize >= .xxLarge || isShortSheet
  }

  private var sheetColor: Color {
    colorScheme == .dark ? Color(red: 0.125, green: 0.121, blue: 0.137) : .surface
  }

  var body: some View {
    GeometryReader { geometry in
      let compact = geometry.size.height < 600
      ScrollViewReader { scroll in
        ScrollView {
          VStack(alignment: .leading, spacing: 28) {
            if let error = model.errorMessage {
              Label(error, systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.danger)
                .font(.subheadline)
                .accessibilityIdentifier("loggerError")
            }
            if isEntryVisible {
              composer
              provisionalSection
            } else {
              reviewContent(compact: compact)
              if scrollSummary { reviewSummary }
            }
          }
          .disabled(model.isSaving || model.isClosing)
          .frame(maxWidth: 600, alignment: .leading)
          .padding(.horizontal, 24)
          .padding(.top, isEntryVisible ? 24 : compact ? 20 : 40)
          .padding(.bottom, compact ? 12 : 24)
          .frame(maxWidth: .infinity)
        }
        .onChange(of: isKeyboardVisible) { _, visible in
          guard visible, isTextFocused, dynamicTypeSize.isAccessibilitySize else { return }
          Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard isTextFocused, isKeyboardVisible else { return }
            scroll.scrollTo("composerInput", anchor: .bottom)
          }
        }
        .task(id: model.state.text) {
          guard isTextFocused, isKeyboardVisible, dynamicTypeSize.isAccessibilitySize else {
            return
          }
          try? await Task.sleep(for: .milliseconds(100))
          guard !Task.isCancelled, isTextFocused, isKeyboardVisible else { return }
          scroll.scrollTo("composerInput", anchor: .bottom)
        }
      }
    }
    .background(sheetColor)
    .scrollDismissesKeyboard(.interactively)
    .animation(
      reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.4),
      value: model.state.items.map(\.id)
    )
    .navigationTitle(isEntryVisible ? "Add meal" : "Review meal")
    .navigationSubtitle(model.date.label(today: appModel.today))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if dynamicTypeSize.isAccessibilitySize {
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("Hide keyboard", systemImage: "keyboard.chevron.compact.down") { hideKeyboard() }
            .labelStyle(.iconOnly)
        }
      }
      ToolbarItem(placement: .cancellationAction) {
        Button("Close", systemImage: "xmark") { close() }
          .disabled(model.isSaving || model.isClosing)
      }
      if model.hasInput {
        ToolbarItem(placement: .topBarTrailing) {
          Menu {
            if !model.state.items.isEmpty {
              Button("Edit description", systemImage: "square.and.pencil") {
                isEditingSource = true
              }
            }
            Button("Discard draft", systemImage: "trash", role: .destructive) {
              isDiscardConfirmPresented = true
            }
          } label: {
            Label("Meal actions", systemImage: "ellipsis")
          }
          .accessibilityIdentifier("mealActions")
          .disabled(model.isEstimating || model.isSaving || model.isClosing)
        }
      }
    }
    .safeAreaInset(edge: .bottom) { bottomBar }
    .navigationDestination(isPresented: $isLibraryPresented) {
      LibraryPickerView { items, foodName, mealIds in
        model.addLibraryItems(items, foodName: foodName, mealIds: mealIds)
        isEditingSource = false
      } onDescribe: { text in
        model.appendDescription(text)
        isEditingSource = true
      }
    }
    .navigationDestination(for: LoggerDestination.self) { destination in
      switch destination {
      case .portion(let id):
        LoggerPortionEditor(model: model, itemId: id)
      case .food(let id):
        LoggerFoodEditor(model: model, itemId: id, runAI: runAI)
      }
    }
    .photosPicker(isPresented: $isPhotosPresented, selection: $photoItem, matching: .images)
    .onChange(of: photoItem) { _, item in
      guard let item else { return }
      photoItem = nil
      let target = photoTarget
      Task {
        if let data = try? await item.loadTransferable(type: Data.self) {
          await attach(data, to: target)
        }
      }
    }
    .fullScreenCover(isPresented: $isCameraPresented) {
      let target = photoTarget == .label ? PhotoTarget.food : photoTarget
      CameraPicker { data in Task { await attach(data, to: target) } }
        .ignoresSafeArea()
    }
    .fullScreenCover(isPresented: $isScannerPresented) {
      DocumentScanner { data in Task { await attachAndEstimate(data, isLabel: true) } }
        .ignoresSafeArea()
    }
    .aiConsentAlert($consentAction)
    .alert("Discard this draft?", isPresented: $isDiscardConfirmPresented) {
      Button("Discard draft", role: .destructive) { discardAndClose() }
      Button("Keep editing", role: .cancel) {}
    } message: {
      Text(
        model.isRestaurant
          ? "The description, photos, and items are removed."
          : "The description, photo, and items are removed.")
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background { Task { await model.saveDraftNow() } }
    }
    .sensoryFeedback(.success, trigger: model.estimateCount)
    .onChange(of: model.estimateCount) { _, _ in
      isEditingSource = false
      hideKeyboard()
      expandedId = nil
    }
    .task { await appModel.libraryStore.load() }
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification))
    {
      _ in isKeyboardVisible = true
    }
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification))
    {
      _ in isKeyboardVisible = false
    }
  }

  private var isEntryVisible: Bool {
    model.state.items.isEmpty || model.isEstimating || model.primaryAction == .estimate
      || isEditingSource
  }

  @ViewBuilder
  private var provisionalSection: some View {
    if model.isEstimating && !model.provisionalItems.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        Text("Foods found").font(.headline)
        ForEach(Array(model.provisionalItems.enumerated()), id: \.offset) { _, item in
          LabeledContent(item.name) {
            Text(item.unit.format(item.grams, maxFractionDigits: 0))
              .foregroundStyle(.secondary)
              .monospacedDigit()
          }
        }
        Text("Still checking nutrition…")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
    }

  }

  // MARK: Composer

  private var composer: some View {
    VStack(alignment: .leading, spacing: 20) {
      Text(model.isRestaurant ? "Restaurant meal" : "What did you eat?")
        .font(.title.bold())

      if model.isRestaurant { restaurantPanel }

      VStack(alignment: .leading, spacing: 8) {
        TextField(
          "What did you eat?", text: $model.state.text,
          prompt: Text(
            model.isRestaurant
              ? "Add details (optional), e.g. shared the fries"
              : model.imageData == nil ? "Describe your meal" : "Add details (optional)"),
          axis: .vertical
        )
        .font(.title3)
        .lineLimit(1...6)
        .focused($isTextFocused)
        .accessibilityIdentifier("mealText")
        .id("composerInput")
        if !model.isRestaurant && model.imageData == nil && model.state.text.isEmpty {
          Text("Try “150 g chicken and rice”")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .onTapGesture { isTextFocused = true }
        }
        if !model.isRestaurant {
          HStack(spacing: 12) {
            Button("Photo of food", systemImage: "camera") {
              if CameraPicker.isAvailable {
                photoTarget = .food
                isCameraPresented = true
              } else {
                pickPhoto(.food)
              }
            }
            .accessibilityIdentifier("attachCamera")
            Button("Choose from Photos", systemImage: "photo.on.rectangle") {
              pickPhoto(.food)
            }
            .accessibilityIdentifier("attachPhotos")
          }
          .buttonStyle(PhotoButtonStyle())
          .labelStyle(.iconOnly)
          .font(.title3)
          .padding(.top, 8)
        }
      }
      .padding(16)
      .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 24))
      .disabled(model.isEstimating)

      if !model.isRestaurant {
        VStack(spacing: 0) {
          sourceRow("Scan label", systemImage: "doc.text.viewfinder", id: "attachScan") {
            runAI {
              if DocumentScanner.isAvailable {
                isScannerPresented = true
              } else {
                pickPhoto(.label)
              }
            }
          }
          Divider().padding(.leading, 44)
          sourceRow("Saved foods", systemImage: "books.vertical", id: "attachLibrary") {
            isLibraryPresented = true
          }
          Divider().padding(.leading, 44)
          sourceRow("Restaurant", systemImage: "fork.knife", id: "attachRestaurant") {
            model.startRestaurant()
          }
        }
        .disabled(model.isEstimating)
      }

      if !model.isRestaurant, let data = model.imageData, let image = UIImage(data: data) {
        photoPreview(image)
      }

      if let stage = model.stage {
        HStack(spacing: 8) {
          Image(systemName: "sparkles")
            .foregroundStyle(Color.brandPrimary)
            .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
          Text(stage.text)
            .font(.subheadline.weight(.medium))
            .contentTransition(.opacity)
            .animation(.easeInOut, value: stage)
          Spacer()
          Button("Cancel") { model.cancelEstimate() }
            .buttonStyle(.borderless)
        }
        .accessibilityElement(children: .combine)
      }
    }
    .animation(.smooth, value: model.isEstimating)
  }

  private struct PhotoButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
      configuration.label
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(.rect)
        .foregroundStyle(Color.brandPrimary)
        .opacity(configuration.isPressed ? 0.5 : 1)

    }
  }

  // MARK: Restaurant

  /// Two photos, what was ordered and what is left. Only the difference is logged.
  private var restaurantPanel: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 12))
      : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
    return VStack(alignment: .leading, spacing: 12) {
      Text("Add a photo of what you ordered and one of what's left. Only what you ate is logged.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      layout {
        restaurantSlot(
          "What you ordered", image: model.imageData, target: .before, id: "restaurantBefore")
        restaurantSlot(
          "What's left", image: model.leftoverImageData, target: .after, id: "restaurantAfter")
      }
      Button {
        model.exitRestaurant()
      } label: {
        Label("Other ways to log", systemImage: "chevron.backward")
          .font(.subheadline)
          .frame(minHeight: 44)
      }
      .accessibilityIdentifier("exitRestaurant")
    }
  }

  @ViewBuilder
  private func restaurantSlot(
    _ title: LocalizedStringKey, image data: Data?, target: PhotoTarget, id: String
  ) -> some View {
    if let data, let image = UIImage(data: data) {
      VStack(alignment: .leading, spacing: 6) {
        Color.clear
          .frame(height: 140)
          .frame(maxWidth: .infinity)
          .overlay {
            Image(uiImage: image).resizable().scaledToFill()
          }
          .clipShape(.rect(cornerRadius: 12))
          .accessibilityElement()
          .accessibilityLabel(Text(title))
          .accessibilityAddTraits(.isImage)
          .accessibilityIdentifier(id)
          .overlay(alignment: .topTrailing) {
            Button("Remove photo", systemImage: "xmark.circle.fill") {
              if target == .before { model.removePhoto() } else { model.removeLeftoverPhoto() }
            }
            .labelStyle(.iconOnly)
            .font(.title2)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, .black.opacity(0.6))
            .frame(width: 44, height: 44)
            .accessibilityIdentifier("\(id)Remove")
          }
        Text(title)
          .font(.subheadline.weight(.medium))
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    } else {
      let tile = VStack(spacing: 8) {
        Image(systemName: target == .before ? "takeoutbag.and.cup.and.straw" : "fork.knife")
          .font(.title2)
          .foregroundStyle(Color.brandPrimary)
        Text(title)
          .font(.subheadline.weight(.medium))
          .multilineTextAlignment(.center)
        Text("Add photo")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, minHeight: 140)
      .padding(.horizontal, 8)
      .foregroundStyle(.primary)
      .background(Color.canvas, in: .rect(cornerRadius: 12))
      .contentShape(.rect(cornerRadius: 12))
      Group {
        if CameraPicker.isAvailable {
          Menu {
            Button("Take photo", systemImage: "camera") {
              photoTarget = target
              isCameraPresented = true
            }
            Button("Choose from Photos", systemImage: "photo.on.rectangle") { pickPhoto(target) }
          } label: {
            tile
          }
        } else {
          Button {
            pickPhoto(target)
          } label: {
            tile
          }
        }
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(title))
      .accessibilityHint("Adds a photo")
      .accessibilityIdentifier(id)
    }
  }

  private func sourceRow(
    _ title: LocalizedStringKey, systemImage: String, id: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: systemImage).font(.title3).foregroundStyle(Color.brandPrimary)
          .frame(minWidth: 32)
        Text(title).font(.body.weight(.medium)).multilineTextAlignment(.leading)
        Spacer()
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
          .foregroundStyle(.secondary)
      }
      .padding(.vertical, 8)
      .frame(minHeight: 64)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(id)
  }

  private func pickPhoto(_ target: PhotoTarget) {
    photoTarget = target
    isPhotosPresented = true
  }

  /// A photo starts the estimate at once; text typed before it is included.
  private func attachAndEstimate(_ data: Data, isLabel: Bool) async {
    if await model.attachPhoto(data, isLabel: isLabel) { runAI(model.estimate) }
  }

  /// A restaurant meal estimates once both photos are attached.
  private func attach(_ data: Data, to target: PhotoTarget) async {
    switch target {
    case .food: await attachAndEstimate(data, isLabel: false)
    case .label: await attachAndEstimate(data, isLabel: true)
    case .before:
      if await model.attachPhoto(data, isLabel: false), model.canEstimate {
        runAI(model.estimate)
      }
    case .after:
      if await model.attachLeftoverPhoto(data), model.canEstimate { runAI(model.estimate) }
    }
  }

  private func photoPreview(_ image: UIImage) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Image(uiImage: image)
        .resizable()
        .scaledToFill()
        .frame(width: 96, height: 96)
        .clipShape(.rect(cornerRadius: 14))
        .accessibilityLabel("Meal photo")
        .overlay(alignment: .topTrailing) {
          Button("Remove photo", systemImage: "xmark.circle.fill") { model.removePhoto() }
            .labelStyle(.iconOnly)
            .font(.title2)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, .black.opacity(0.6))
            .frame(width: 44, height: 44)
            .offset(x: 14, y: -14)
            .disabled(model.isEstimating)
        }
      if model.state.isLabel {
        Text("Nutrition label")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
    }
  }

  // MARK: Review

  private func reviewContent(compact: Bool) -> some View {
    VStack(alignment: .leading, spacing: compact ? 12 : 20) {
      ForEach(Array(model.state.items.enumerated()), id: \.element.id) { index, item in
        LoggerReviewItem(
          model: model, item: item, index: index, isExpanded: expandedId == item.id
        ) {
          expandedId = expandedId == item.id ? nil : item.id
        }
        Divider()
      }
      Button {
        isEditingSource = true
      } label: {
        Label("Add food", systemImage: "plus")
          .frame(minHeight: 44)
      }
      .accessibilityIdentifier("addFood")
    }
    .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: expandedId)
  }

  // MARK: Bottom bar

  private var reviewSummary: some View {
    let day = appModel.dayStore.merged(model.date)
    let stacked = dynamicTypeSize.isAccessibilitySize
    let layout =
      stacked
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
    return VStack(alignment: .leading, spacing: 6) {
      layout {
        Text(
          model.hasInvalidEdits
            ? "Last valid total" : model.hasAIItems ? "Estimated total" : "Meal total"
        )
        .foregroundStyle(.secondary)
        if !stacked { Spacer(minLength: 0) }
        KcalText(value: model.totals.calories).font(.title.bold())
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("reviewTotal")
      if let day {
        // Exclude the current entry while a save is in progress.
        DayImpact(
          goals: day.goals, eaten: day.totals(excluding: model.state.entryId),
          meal: model.totals, keyboardVisible: isKeyboardVisible)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var bottomBar: some View {
    VStack(spacing: 8) {
      if !isEntryVisible && !scrollSummary { reviewSummary }
      if model.hasInvalidEdits {
        Text("Correct the highlighted values before logging.")
          .font(.footnote)
          .foregroundStyle(Color.danger)
          .accessibilityIdentifier("invalidEdits")
      }
      if model.isStale {
        Text("Your photo or description changed. Update the estimate before logging.")
          .font(.footnote)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      }
      if model.canRestorePreviousEstimate {
        Button("Use previous estimate") {
          model.restorePreviousEstimate()
          isEditingSource = false
        }
        .frame(minHeight: 44)
        .accessibilityIdentifier("restoreEstimate")
      }
      // Accessibility sizes use the native keyboard toolbar to leave the full row for the action.
      HStack(spacing: 8) {
        Button(action: primary) {
          Group {
            if model.isSaving {
              ProgressView()
            } else if model.isEstimating {
              ProgressView()
            } else if model.primaryAction == .estimate || model.state.items.isEmpty {
              Text(dynamicTypeSize.isAccessibilitySize ? "Estimate" : "Estimate nutrition")
            } else if isEntryVisible {
              Text("Review meal")
            } else {
              Text("Log meal")
            }
          }
          .font(.headline)
          .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
          .frame(maxWidth: .infinity, minHeight: 28)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .disabled(isPrimaryDisabled)
        .accessibilityIdentifier("loggerPrimary")
        .accessibilityLabel(primaryAccessibilityLabel)
        if isKeyboardVisible && !dynamicTypeSize.isAccessibilitySize {
          Button("Hide keyboard", systemImage: "keyboard.chevron.compact.down") { hideKeyboard() }
            .labelStyle(.iconOnly)
            .font(.headline)
            .frame(minWidth: 44, minHeight: 44)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .transition(.opacity)
        }
      }
      .animation(.smooth(duration: 0.2), value: isKeyboardVisible)
    }
    .frame(maxWidth: 600)
    .padding(.horizontal, 24)
    .padding(.vertical, 12)
    .frame(maxWidth: .infinity)
    .background(sheetColor)
    .overlay(alignment: .top) { if !isEntryVisible { Divider() } }
  }

  private var isPrimaryDisabled: Bool {
    if model.isEstimating || model.isSaving || model.isClosing { return true }
    if model.primaryAction == .estimate || model.state.items.isEmpty {
      return !model.canEstimate
    }
    return model.hasInvalidEdits || AnalyzeGate.logBlockReason(model.state.items) != nil
  }

  private func primary() {
    hideKeyboard()
    if model.primaryAction == .estimate || model.state.items.isEmpty {
      runAI(model.estimate)
      return
    }
    if isEntryVisible {
      isEditingSource = false
      return
    }
    Task {
      if await model.log() {
        dismiss()
      }
    }
  }

  /// Runs an AI action, asking for consent first when needed.
  private func runAI(_ action: @escaping () -> Void) {
    if appModel.isAIConsentGiven {
      action()
    } else {
      consentAction = action
    }
  }

  private var primaryAccessibilityLabel: String {
    if model.isSaving { return String(localized: "Saving meal") }
    if model.isEstimating { return String(localized: "Estimating nutrition") }
    if model.primaryAction == .estimate || model.state.items.isEmpty {
      return String(localized: "Estimate nutrition")
    }
    return isEntryVisible ? String(localized: "Review meal") : String(localized: "Log meal")
  }

  /// Close starts the next meal fresh: it discards the input, after a confirmation when there is any.
  private func close() {
    hideKeyboard()
    if model.hasInput {
      isDiscardConfirmPresented = true
    } else {
      discardAndClose()
    }
  }

  private func discardAndClose() {
    Task { if await model.clearDraft() { dismiss() } }
  }

  private func hideKeyboard() {
    isTextFocused = false
    UIApplication.shared.sendAction(
      #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
  }
}

/// Where a picked or taken photo goes.
private enum PhotoTarget {
  case food
  case label
  /// Restaurant meal: what was ordered.
  case before
  /// Restaurant meal: what is left.
  case after
}

/// Show the balance and any overages first. Expand for the daily totals.
private struct DayImpact: View {
  var goals: MacroTotals
  var eaten: MacroTotals
  var meal: MacroTotals
  var keyboardVisible: Bool
  @State private var expanded = false
  @Environment(\.colorScheme) private var scheme

  private var amber: Color {
    scheme == .dark
      ? Color(red: 1, green: 0.76, blue: 0.48) : Color(red: 0.58, green: 0.25, blue: 0.03)
  }

  private var after: MacroTotals { eaten + meal }
  private var hasTarget: Bool { goals.calories > 0 }
  /// Rounded, so the text never says "0 over".
  private var caloriesLeft: Double { (goals.calories - after.calories).rounded() }

  var body: some View {
    let shown = expanded ? macros : macros.filter(\.isOver)
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 6) {
          Group {
            if !hasTarget {
              Text("Today after logging: \(Self.format(after.calories)) kcal")
            } else if caloriesLeft < 0 {
              Text("\(Self.format(-caloriesLeft)) kcal over target").foregroundStyle(amber)
            } else {
              Text("\(Self.format(caloriesLeft)) kcal left after logging")
            }
          }
          .font(.body.weight(.semibold))
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("Calories after this meal")
          .accessibilityValue(calorieValue)
          .accessibilityIdentifier("dayRemaining")
          if expanded {
            Text("Before this meal: \(Self.format(eaten.calories)) kcal")
            if hasTarget {
              Text("After: \(Self.format(after.calories)) of \(Self.format(goals.calories)) kcal")
            }
          }
        }
        Spacer(minLength: 0)
        Button {
          expanded.toggle()
        } label: {
          Image(systemName: expanded ? "chevron.up" : "chevron.down")
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel("Daily nutrition")
        .foregroundStyle(.secondary)
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .accessibilityIdentifier("toggleDayDetails")
      }
      if !shown.isEmpty {
        FlowLayout(spacing: 8) {
          ForEach(shown) { macro in
            if macro.isOver {
              Text("\(macro.title) \(Self.format(macro.over)) g over")
                .foregroundStyle(amber)
                .fontWeight(.semibold)
            } else if macro.goal > 0 {
              Text("\(macro.title) \(Self.format(macro.total)) of \(Self.format(macro.goal)) g")
            } else {
              Text("\(macro.title) \(Self.format(macro.total)) g")
            }
          }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Macros after this meal")
        .accessibilityValue(macroValue(shown))
        .accessibilityIdentifier("dayMacros")
      }
    }
    .font(.subheadline)
    .monospacedDigit()
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("dayImpact")
    .onChange(of: keyboardVisible) { _, visible in
      if visible { expanded = false }
    }
  }

  private var calorieValue: String {
    guard hasTarget else {
      return String(
        localized:
          "\(Self.format(after.calories)) kilocalories today, \(Self.format(eaten.calories)) before this meal"
      )
    }
    let balance =
      caloriesLeft < 0
      ? String(localized: "\(Self.format(-caloriesLeft)) over")
      : String(localized: "\(Self.format(caloriesLeft)) left")
    return String(
      localized:
        "\(Self.format(after.calories)) of \(Self.format(goals.calories)) kilocalories, \(balance)"
    )
  }

  /// Over macros first, so VoiceOver reads what needs attention before the rest.
  private func macroValue(_ shown: [ImpactMacro]) -> String {
    let over = shown.filter(\.isOver).map {
      String(localized: "\($0.title) \(Self.format($0.over)) grams over.")
    }
    let rest = shown.filter { !$0.isOver }.map {
      $0.goal > 0
        ? String(
          localized: "\($0.title) \(Self.format($0.total)) of \(Self.format($0.goal)) grams.")
        : String(localized: "\($0.title) \(Self.format($0.total)) grams.")
    }
    return (over + rest).joined(separator: " ")
  }

  private var macros: [ImpactMacro] {
    [
      ImpactMacro(
        title: String(localized: "Protein"), goal: goals.protein, eaten: eaten.protein,
        meal: meal.protein),
      ImpactMacro(
        title: String(localized: "Carbs"), goal: goals.carbs, eaten: eaten.carbs,
        meal: meal.carbs),
      ImpactMacro(
        title: String(localized: "Fat"), goal: goals.fat, eaten: eaten.fat, meal: meal.fat),
    ]
  }

  static func format(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0)))
  }
}

private struct ImpactMacro: Identifiable {
  var title: String
  var goal: Double
  var eaten: Double
  var meal: Double
  var id: String { title }
  var total: Double { eaten + meal }
  /// Rounded grams over the goal; 0 with no goal.
  var over: Double { goal > 0 ? max(0, (total - goal).rounded()) : 0 }
  var isOver: Bool { over > 0 }
}
