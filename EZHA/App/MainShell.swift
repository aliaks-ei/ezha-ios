import EZHAKit
import SwiftUI

/// Signed-in shell: four tabs, the "Log meal" tab bar button, the toast, and the logger sheet.
struct MainShell: View {
  @Environment(AppModel.self) private var appModel
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.colorScheme) private var colorScheme
  private var usesPhoneBar: Bool { UIDevice.current.userInterfaceIdiom == .phone }

  @State private var loggerDate: DateKey?

  var body: some View {
    @Bindable var appModel = appModel
    // Selecting the log tab opens the logger and keeps the current tab.
    let selection = Binding<AppModel.Tab>(
      get: { appModel.selectedTab },
      set: { tab in
        if tab == .log { openLogger() } else { appModel.selectedTab = tab }
      })
    TabView(selection: selection) {
      Tab("Today", systemImage: "sun.max", value: AppModel.Tab.today) {
        TodayView(openLogger: openLogger)
          .toolbarVisibility(usesPhoneBar ? .hidden : .automatic, for: .tabBar)
      }
      Tab("Suggestions", systemImage: "sparkles", value: AppModel.Tab.suggestions) {
        SuggestionsView()
          .toolbarVisibility(usesPhoneBar ? .hidden : .automatic, for: .tabBar)
      }
      Tab("Library", systemImage: "books.vertical", value: AppModel.Tab.library) {
        LibraryView()
          .toolbarVisibility(usesPhoneBar ? .hidden : .automatic, for: .tabBar)
      }
      Tab("Settings", systemImage: "gearshape", value: AppModel.Tab.settings) {
        SettingsView()
          .toolbarVisibility(usesPhoneBar ? .hidden : .automatic, for: .tabBar)
      }
      if !usesPhoneBar {
        Tab(value: AppModel.Tab.log, role: .search) {
          Color.clear
        } label: {
          Label {
            Text("Log meal")
          } icon: {
            Image(uiImage: logIcon)
          }
        }
      }
    }
    .tabBarMinimizeBehavior(.onScrollDown)
    .safeAreaBar(edge: .bottom, spacing: 0) {
      if usesPhoneBar {
        PhoneBar(selection: $appModel.selectedTab) { openLogger() }
      }
    }
    .sensoryFeedback(.success, trigger: appModel.logSuccessCount)
    .overlay { ToastOverlay(toast: $appModel.toast).padding(.bottom, 64) }
    .sheet(item: $loggerDate) { date in
      // No zoom transition: from the old tab bar accessory source it hit a UIKit assertion
      // (_morphPreviewFromCurrentState) on iOS 26.4. Not tried from the toolbar button.
      LoggerView(date: date)
    }
    .task {
      await appModel.sync.refresh()
      await appModel.sync.run()
      await appModel.targetsStore.load()
    }
    .onChange(of: scenePhase) { _, phase in
      guard phase == .active else { return }
      appModel.refreshToday()
      if OpenLoggerIntent.consumePendingRequest() { appModel.openLoggerForToday() }
      Task { await appModel.sync.run() }
    }
    .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
      appModel.refreshToday()
    }
    .onChange(of: appModel.isLoggerRequested, initial: true) { _, requested in
      guard requested else { return }
      appModel.isLoggerRequested = false
      openLogger()
    }
  }

  /// The brand color resolved for the current appearance: an original-mode image does not adapt.
  private var logIcon: UIImage {
    let traits = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
    let color = UIColor(Color.brandPrimary).resolvedColor(with: traits)
    // Bake the two colors into pixels so the tab bar cannot restore the symbol's green palette.
    let size = CGSize(width: 28, height: 28)
    return UIGraphicsImageRenderer(size: size).image { renderer in
      let context = renderer.cgContext
      context.setFillColor(color.cgColor)
      context.fillEllipse(in: CGRect(origin: .zero, size: size))
      context.setStrokeColor((colorScheme == .dark ? UIColor.black : UIColor.white).cgColor)
      context.setLineWidth(2.5)
      context.setLineCap(.round)
      context.move(to: CGPoint(x: 7.5, y: 14))
      context.addLine(to: CGPoint(x: 20.5, y: 14))
      context.move(to: CGPoint(x: 14, y: 7.5))
      context.addLine(to: CGPoint(x: 14, y: 20.5))
      context.strokePath()
    }.withRenderingMode(.alwaysOriginal)
  }

  private func openLogger(_ date: DateKey? = nil) {
    loggerDate = date ?? appModel.selectedDate
  }
}

/// The phone action needs a solid background across its entire hit area.
private struct PhoneBar: View {
  @Binding var selection: AppModel.Tab
  var logMeal: () -> Void
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.verticalSizeClass) private var verticalSizeClass
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var compact: Bool { verticalSizeClass == .compact }
  private var diameter: CGFloat { compact ? 52 : 64 }

  var body: some View {
    HStack(spacing: 8) {
      HStack(spacing: 0) {
        destination(.today, "Today", "sun.max.fill")
        destination(.suggestions, "Suggestions", "sparkles")
        destination(.library, "Library", "books.vertical.fill")
        destination(.settings, "Settings", "gearshape.fill")
      }
      .padding(4)
      .glassEffect(.regular, in: .capsule)
      .animation(reduceMotion ? nil : .snappy, value: selection)

      Button(action: logMeal) {
        Image(systemName: "plus")
          .font(.system(size: compact ? 22 : 27, weight: .semibold))
          .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
          .frame(width: diameter, height: diameter)
          .background(Color.brandPrimary, in: .circle)
          .contentShape(.circle)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Log meal")
      .accessibilityIdentifier("logMealAction")
    }
    .padding(.horizontal, 16)
    .padding(.bottom, 4)
    .frame(maxWidth: 560)
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(.isTabBar)
  }

  private func destination(_ tab: AppModel.Tab, _ title: LocalizedStringKey, _ symbol: String)
    -> some View
  {
    let selected = selection == tab
    return Button {
      selection = tab
    } label: {
      VStack(spacing: 3) {
        Image(systemName: symbol).font(.system(size: 21, weight: .medium))
        if !compact {
          Text(title)
            .font(.caption2.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.large)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
      }
      .foregroundStyle(selected ? Color.brandPrimary : Color.primary)
      .frame(maxWidth: .infinity, minHeight: diameter - 8)
      .background(selected ? Color.primary.opacity(0.07) : Color.clear, in: .capsule)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(title))
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
