import SwiftUI

struct LibraryPendingDownloadsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Set<AudibleBook.ID> = []

    let model: WorkspaceModel
    let account: UUID
    let onDownload: () -> Void

    var body: some View {
        let titles = model.pendingDownloads(for: account)
        let ready = Set(titles.lazy.filter { $0.status == .ready }.map(\.id))
        let selected = selection.intersection(ready)
        VStack(alignment: .leading, spacing: 12) {
            Text("Download New Titles")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Select new titles to back up with your saved download options. Already saved titles are skipped.")
                .foregroundStyle(.secondary)
            if titles.isEmpty {
                ContentUnavailableView("No Titles Waiting for Backup", systemImage: "checkmark.circle")
            } else {
                Table(titles, selection: $selection) {
                    TableColumn("Title", value: \.name)
                        .width(min: 165, ideal: 225)
                    TableColumn("Author", value: \.authors)
                        .width(min: 95, ideal: 130)
                    TableColumn("Backup Status", value: \.statusLabel)
                        .width(min: 160, ideal: 184)
                }
                .accessibilityLabel("New titles and backup status")
                .contextMenu(forSelectionType: AudibleBook.ID.self) { ids in
                    Button("Dismiss from List") { model.dismissPendingDownloads(ids, account: account) }
                        .disabled(ids.isEmpty)
                }
            }
            if model.isCheckingFiles {
                ProgressView("Checking saved files…").controlSize(.small)
            }
            HStack {
                Button("Select All Ready") { selection = ready }.disabled(ready.isEmpty)
                Button("Dismiss Selected") { model.dismissPendingDownloads(selection, account: account) }
                    .disabled(selection.isEmpty)
                    .appHelp("Remove these titles from the backup list and keep them in the library.")
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Download Selected") {
                    if model.queuePendingDownloads(selected, account: account) {
                        dismiss()
                        onDownload()
                    }
                }
                .disabled(selected.isEmpty || !model.canRequestDownloads || model.activeAccountID != account
                          || model.isCheckingFiles || model.isRefreshing || model.isScanning || !model.layout.isValid)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(minWidth: 620, idealWidth: 680, minHeight: 360, idealHeight: 440)
        .task {
            guard model.activeAccountID == account else { return }
            await model.recheckFiles()
        }
        .onChange(of: Set(titles.map(\.id))) { _, ids in selection.formIntersection(ids) }
    }
}
