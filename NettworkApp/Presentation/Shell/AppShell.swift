import NetworkModel
import SwiftUI
import WorkspaceChangeControl

struct AppShell: View {
    let router: AppRouter

    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    var body: some View {
        #if os(iOS)
            if horizontalSizeClass == .compact {
                CompactAppShell(router: router)
            } else {
                WorkbenchAppShell(router: router)
            }
        #else
            WorkbenchAppShell(router: router)
        #endif
    }
}

private struct WorkbenchAppShell: View {
    let router: AppRouter
    @Environment(WorkspaceShellState.self) private var workspace

    var body: some View {
        workspace.features.workbench(router: router)
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    WorkspaceSyncButton()
                }
            }
    }
}

private struct CompactAppShell: View {
    @Bindable var router: AppRouter

    var body: some View {
        TabView(selection: $router.compactTab) {
            ForEach(CompactTab.allCases) { tab in
                NavigationStack(path: path(of: tab)) {
                    CompactTabHome(tab: tab)
                        .appDestinations()
                }
                .tabItem {
                    Label(tab.title, systemImage: tab.symbolName)
                        .accessibilityIdentifier("shell.tab.\(tab.rawValue)")
                }
                .tag(tab)
            }
        }
        // `initial` also applies a link that launched the app, before this view existed.
        .onChange(of: router.deepLinkRequest, initial: true) { _, request in
            guard let request else { return }
            router.deepLinkRequest = nil
            router.compactTab = .explore
            router.compactPaths[.explore] = [request.route]
        }
    }

    private func path(of tab: CompactTab) -> Binding<[AppRoute]> {
        Binding(get: { router.compactPaths[tab] ?? [] }, set: { router.compactPaths[tab] = $0 })
    }
}

private struct CompactTabHome: View {
    let tab: CompactTab

    var body: some View {
        Group {
            if tab.sections.count == 1, let section = tab.sections.first {
                FeatureDestinationScreen(section: section)
            } else {
                List {
                    ForEach(CompactMoreGroup.allCases) { group in
                        Section(group.title) {
                            ForEach(group.sections) { section in
                                NavigationLink(value: AppRoute.section(section)) {
                                    Label(section.title, systemImage: section.symbolName)
                                }
                                .accessibilityIdentifier("shell.more.\(section.rawValue)")
                            }
                        }
                    }
                }
                .navigationTitle(tab.title)
            }
        }
    }
}

enum CompactMoreGroup: String, CaseIterable, Identifiable {
    case infrastructure
    case operations
    case workspace

    var id: String { rawValue }

    var title: String {
        switch self {
        case .infrastructure: "Infrastructure"
        case .operations: "Operations"
        case .workspace: "Workspace"
        }
    }

    var sections: [AppSection] {
        switch self {
        case .infrastructure: [.floorPlans, .racks, .scan]
        case .operations: [.reports, .audit, .reconciliation]
        case .workspace: [.importExport, .templates, .labels, .administration]
        }
    }
}

private struct AppRouteView: View {
    let route: AppRoute
    @Environment(WorkspaceShellState.self) private var workspace

    var body: some View {
        switch route {
        case .section(let section):
            workspace.features.destination(for: section)
        case .object(let identifier):
            workspace.features.destination(for: ObjectID(identifier))
        case .trace(let portID):
            workspace.features.trace(from: portID)
        case .rack(let objectID):
            workspace.features.rack(containing: objectID)
        }
    }
}

private struct FeatureDestinationScreen: View {
    let section: AppSection
    @Environment(WorkspaceShellState.self) private var workspace

    var body: some View {
        workspace.features.destination(for: section)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    WorkspaceSyncButton()
                }
            }
    }
}

private struct WorkspaceSyncButton: View {
    @Environment(WorkspaceShellState.self) private var workspace

    var body: some View {
        Menu {
            Text(workspace.syncStatus.title)
            Text(workspace.syncStatus.detail)
            Divider()
            Button {
                Task { await workspace.synchronizeForeground() }
            } label: {
                Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(workspace.syncStatus == .loading || workspace.syncStatus == .syncing)
        } label: {
            #if os(macOS)
                StatusIndicator(status: workspace.syncStatus, style: .inline)
            #else
                StatusIndicator(status: workspace.syncStatus)
            #endif
        }
        .help(workspace.syncStatus.detail)
        .accessibilityIdentifier("workspace.sync-status")
        .accessibilityHint("View synchronization status or sync the workspace now.")
    }
}

extension View {
    /// Resolves every `AppRoute` pushed inside the surrounding navigation stack.
    func appDestinations() -> some View {
        navigationDestination(for: AppRoute.self) { route in
            AppRouteView(route: route)
        }
    }
}
