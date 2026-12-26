import SwiftUI
import UIKit

@main
struct AppleTodoApp: App {
    @State private var store = FocusStore()

    var body: some Scene {
        WindowGroup {
            WorkspaceView(store: store)
                .preferredColorScheme(store.data.preferences.theme == "深色" ? .dark :
                                      store.data.preferences.theme == "浅色" ? .light : nil)
        }
    }
}

enum WorkspacePage: String, CaseIterable, Identifiable {
    case home = "待办", collections = "待办集", insights = "数据统计", settings = "我的"
    var id: Self { self }
    var icon: String {
        switch self {
        case .home: "line.3.horizontal"
        case .collections: "list.bullet.rectangle"
        case .insights: "chart.pie"
        case .settings: "person.fill"
        }
    }
}

struct WorkspaceView: View {
    let store: FocusStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var page: WorkspacePage = .home

    var body: some View {
        Group {
            if sizeClass == .regular {
                NavigationSplitView {
                    List {
                        Section("苹果todo") {
                            ForEach(WorkspacePage.allCases) { item in
                                Button { page = item } label: {
                                    Label(item.rawValue, systemImage: item.icon)
                                        .foregroundStyle(page == item ? Color.orchard : .primary)
                                        .padding(.vertical, 7)
                                }
                                .accessibilityAddTraits(page == item ? .isSelected : [])
                            }
                        }
                    }
                    .navigationTitle("苹果todo")
                    .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 300)
                } detail: {
                    NavigationStack { destination(page) }
                }
            } else {
                TabView(selection: $page) {
                    ForEach(WorkspacePage.allCases) { item in
                        NavigationStack { destination(item) }
                            .tabItem { Label(item.rawValue, systemImage: item.icon) }
                            .tag(item)
                    }
                }
            }
        }
        .tint(Color.orchard)
        .onOpenURL { url in
            if url.scheme == "appletodo" && url.host == "focus" { page = .home }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                store.reconcile(refresh: true)
                store.reloadSyncConfiguration()
                store.syncNow()
            }
            if phase == .background { store.pauseIfOutside() }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(60)) } catch { break }
                store.syncNow()
            }
        }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
                if scenePhase == .active { store.reconcile() }
            }
        }
        .alert("苹果todo", isPresented: Binding(get: { store.issue != nil }, set: { if !$0 { store.clearIssue() } })) {
            Button("知道了", role: .cancel) { store.clearIssue() }
        } message: { Text(store.issue ?? "") }
    }

    @ViewBuilder
    private func destination(_ item: WorkspacePage) -> some View {
        switch item {
        case .home: HomePage(store: store, openInsights: { page = .insights }, openSettings: { page = .settings })
        case .collections: TasksPage(store: store, openFocus: {})
        case .insights: InsightsPage(store: store)
        case .settings: SettingsPage(store: store)
        }
    }
}

extension Color {
    static let orchard = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.76, green: 0.88, blue: 0.59, alpha: 1)
            : UIColor(red: 0.24, green: 0.36, blue: 0.21, alpha: 1)
    })
    static let focusInk = Color(red: 0.12, green: 0.19, blue: 0.15)
    static let focusMint = Color(red: 0.82, green: 0.94, blue: 0.65)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let workspaceBackground = Color(uiColor: .systemGroupedBackground)
}

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .background(Color.surface.opacity(0.94), in: RoundedRectangle(cornerRadius: 24))
    }
}

struct GlassPanel<Content: View>: View {
    var radius: CGFloat = 24
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .appLiquidGlass(cornerRadius: radius)
            .shadow(color: .black.opacity(0.06), radius: 16, y: 7)
    }
}

extension View {
    @ViewBuilder
    func appLiquidGlass(cornerRadius: CGFloat) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.30), lineWidth: 1))
        }
        #else
        self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(.white.opacity(0.30), lineWidth: 1))
        #endif
    }
}
