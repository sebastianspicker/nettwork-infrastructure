import SwiftUI

extension View {
    /// Reloads what this view shows after a sync or a completed work order changed the workspace.
    func refreshesWithWorkspace(_ reload: @escaping @MainActor () async -> Void) -> some View {
        modifier(WorkspaceRefresh(reload: reload))
    }
}

private struct WorkspaceRefresh: ViewModifier {
    let reload: @MainActor () async -> Void
    @Environment(WorkspaceShellState.self) private var workspace: WorkspaceShellState?

    func body(content: Content) -> some View {
        content.onChange(of: workspace?.dataRevision) { Task { await reload() } }
    }
}
