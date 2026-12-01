import AppKit
import SwiftUI

struct BookFilesView: View {
    private enum Detail: Identifiable {
        case conversion(BookFileCopy)
        case editor(BookEditRequest)
        case archive(PortableArchiveRequest)

        var id: String {
            switch self {
            case .conversion(let copy): copy.id
            case .editor(let request): request.id.uuidString
            case .archive(let request): request.id.uuidString
            }
        }
    }

    let model: WorkspaceModel
    let request: BookFilesRequest
    @Environment(\.dismiss) private var dismiss
    @State private var copies: [BookFileCopy] = []
    @State private var selection: String?
    @State private var detail: Detail?
    @State private var pendingTrash: BookFileCopy?
    @State private var showTrashConfirmation = false
    @State private var loading = true
    @State private var working = false
    @State private var error: String?
    @State private var reviewedMissing: Set<[URL]> = []
    @State private var presentingMissing = false

    private var selected: BookFileCopy? { copies.first { $0.id == selection } }
    private var canChange: Bool { model.canManageBookFiles(request) && !working }
    private var deviceCopy: BookFileCopy? {
        if let selected { return selected.isPlayable ? selected : nil }
        return copies.first { $0.isPlayable && $0.kind != .edited }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Manage Book Files").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(request.book.title).font(.headline)
            }
            .padding([.horizontal, .top], 20)

            Table(copies, selection: $selection) {
                TableColumn("Copy") { copy in
                    Text(copy.kind.title).lineLimit(1)
                }
                .width(min: 112, ideal: 132)
                TableColumn("Format") { Text($0.format) }
                    .width(min: 48, ideal: 56)
                TableColumn("Files") { Text($0.members.count, format: .number) }
                    .width(min: 34, ideal: 42)
                TableColumn("Size") { Text($0.bytes, format: .byteCount(style: .file)) }
                    .width(min: 64, ideal: 82)
                TableColumn("Status") { copy in
                    Text(copy.status)
                }
                .width(min: 96, ideal: 116)
                TableColumn("Location") { copy in
                    Text(copy.location).lineLimit(1).truncationMode(.middle).appHelp(copy.location)
                }
                .width(min: 120, ideal: 210)
            }
            .accessibilityLabel("Saved copies and companion files")
            .frame(minHeight: 160, maxHeight: .infinity)
            .overlay {
                if loading { ProgressView("Checking book files…") }
                else if copies.isEmpty {
                    ContentUnavailableView("No Saved Files", systemImage: "folder",
                                           description: Text("Download the book or link audio files you already have."))
                }
            }

            if let selected { copyDetails(selected) }
            if let error {
                Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red)
                    .accessibilityAddTraits(.updatesFrequently).padding(.horizontal, 20)
            }
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack { fileControls; Spacer(); finishControls }
                VStack(alignment: .leading, spacing: 12) {
                    HStack { fileControls }
                    HStack { Spacer(); finishControls }
                }
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(minWidth: 680, idealWidth: 880, minHeight: 410, idealHeight: 540)
        .task(id: model.isTransferring) { await refresh(offerMissingReview: loading) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard !loading, !working, !presentingMissing, detail == nil, !showTrashConfirmation else { return }
            Task { await refresh(offerMissingReview: true) }
        }
        .sheet(item: $detail, onDismiss: { Task { await refresh() } }) { sheet in
            switch sheet {
            case .archive(let request): PortableArchiveView(model: model, request: request)
            case .editor(let request): BookEditorView(model: model, request: request)
            case .conversion(let copy):
                BookFileConversionView(model: model, request: request, copy: copy)
            }
        }
        .alert("Move Book Files to Trash?", isPresented: $showTrashConfirmation, presenting: pendingTrash) { copy in
            Button("Cancel", role: .cancel) { pendingTrash = nil }
            Button("Move to Trash", role: .destructive) {
                let warned = copy.isCompleteAudio && copies.filter(\.isCompleteAudio).count == 1
                perform { try await model.trashBookFileCopy(copy, request: request, warnedLastCopy: warned) }
                pendingTrash = nil
            }
        } message: { copy in
            if copy.isCompleteAudio, copies.filter(\.isCompleteAudio).count == 1 {
                Text("This is the last complete audio copy DownAudible knows about. You can recover these files from Trash.")
            } else {
                Text("You can recover the selected files for “\(request.book.title)” from Trash.")
            }
        }
        .interactiveDismissDisabled(working)
    }

    private func copyDetails(_ copy: BookFileCopy) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(copy.kind.title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if let added = copy.added, copy.kind == .converted || copy.kind == .edited {
                    Text("Converted \(added.formatted(date: .abbreviated, time: .shortened))")
                        .foregroundStyle(.secondary)
                } else if copy.isExternal {
                    Text("Linked file\(copy.members.count == 1 ? "" : "s")").foregroundStyle(.secondary)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(copy.members, id: \.url) { member in
                        HStack {
                            Text(member.url.path(percentEncoded: false)).textSelection(.enabled)
                                .lineLimit(1).truncationMode(.middle).appHelp(member.url.path)
                            if !member.isAvailable {
                                Label(member.isMissing ? "Missing" : "Changed", systemImage: "exclamationmark.circle")
                                    .foregroundStyle(.secondary).fixedSize()
                            }
                        }
                        .contextMenu {
                            Button("Open File") { NSWorkspace.shared.open(member.url) }.disabled(!member.isAvailable)
                            Button("Show in Finder") { reveal([member.url]) }.disabled(member.revision == nil)
                            Button("Copy Path") { copyPaths([member.url]) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
            .frame(minHeight: 28, maxHeight: 100)
            .accessibilityLabel("Files in this copy")
        }
        .padding(.horizontal, 20)
    }

    @ViewBuilder private var fileControls: some View {
        Button("Link Audio Files…") {
            let paths = Panels.openAudio(allowFolders: false)
            if !paths.isEmpty { perform { try await model.linkBookFileCopy(paths, request: request) } }
        }
        .disabled(!canChange)
        Button("Recheck") { Task { await refresh(offerMissingReview: true) } }.disabled(loading || working)
        Menu("File Actions") {
            if let copy = selected {
                Button(copy.members.count == 1 ? "Open" : "Open First File") {
                    if let first = copy.availableFiles.first { NSWorkspace.shared.open(first) }
                }
                .disabled(copy.availableFiles.isEmpty)
                Button("Show in Finder") { reveal(copy.availableFiles) }.disabled(copy.availableFiles.isEmpty)
                Button(copy.members.count == 1 ? "Copy Path" : "Copy Paths") { copyPaths(copy.files) }
                if copy.kind.isAudio {
                    Divider()
                    Button("Convert…") { detail = .conversion(copy) }.disabled(!canChange || !copy.isComplete)
                    Button("Edit This Copy…") {
                        if let request = model.bookFileEditorRequest(copy, request: request) { detail = .editor(request) }
                    }
                    .disabled(!canChange || !copy.isComplete || !model.canOpenBookEditor)
                }
                if copy.hasUnavailableFiles || copy.isExternal || copy.canTrash {
                    Divider()
                    if copy.hasUnavailableFiles {
                        if copy.missingFiles.isEmpty {
                            Button("Locate Files…") { locate(copy) }.disabled(!canChange)
                        } else {
                            Button("Resolve Missing Files…") { reviewMissing(copy) }.disabled(!canChange)
                        }
                        if copy.archiveRoot != nil {
                            Button("Repair from Backup…") { repair(copy) }.disabled(!canChange)
                        }
                    }
                    if copy.isExternal {
                        Button("Unlink") { perform { try await model.unlinkBookFileCopy(copy, request: request) } }
                            .disabled(!canChange)
                            .appHelp("Remove this reference and keep the files on disk.")
                    }
                    if copy.canTrash {
                        Button("Move to Trash…", role: .destructive) {
                            pendingTrash = copy
                            showTrashConfirmation = true
                        }
                        .disabled(!canChange || copy.hasUnavailableFiles)
                    }
                }
            }
        }
        .disabled(selected == nil)
    }

    @ViewBuilder private var finishControls: some View {
        Button("Copy to Device or Drive…", action: copyToDevice).disabled(!canChange || deviceCopy == nil)
        Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).disabled(working)
    }

    private func refresh(offerMissingReview: Bool = false) async {
        let updated = await model.bookFileCopies(request)
        guard !Task.isCancelled else { return }
        copies = updated
        if let selection, !updated.contains(where: { $0.id == selection }) { self.selection = nil }
        if loading { selection = updated.first { $0.isPlayable && $0.kind != .edited }?.id }
        loading = false
        #if HELP_SCREENSHOTS
        if model.helpScreenshotBookFileCopies != nil { return }
        #endif
        if offerMissingReview, canChange,
           let missing = updated.first(where: { !$0.missingFiles.isEmpty && !reviewedMissing.contains($0.missingFiles) }) {
            reviewMissing(missing)
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        error = nil
        working = true
        Task {
            do { try await action() }
            catch { self.error = error.localizedDescription }
            await refresh()
            working = false
        }
    }

    private func reveal(_ files: [URL]) { NSWorkspace.shared.activateFileViewerSelecting(files) }

    private func copyPaths(_ files: [URL]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(files.map(\.path).joined(separator: "\n"), forType: .string)
    }

    private func locate(_ copy: BookFileCopy) {
        let formats = Set(copy.members.filter { !$0.isAvailable }.map { $0.url.pathExtension })
        let files = Panels.openBookFiles(extensions: formats.sorted(), prompt: "Link")
        if !files.isEmpty { perform { try await model.locateBookFileCopy(copy, paths: files, request: request) } }
    }

    private func reviewMissing(_ copy: BookFileCopy) {
        guard !presentingMissing else { return }
        presentingMissing = true
        defer { presentingMissing = false }
        reviewedMissing.insert(copy.missingFiles)
        selection = copy.id
        let alert = Self.missingFilesAlert(for: request.book.title, copy: copy)
        switch alert.runModal() {
        case .alertFirstButtonReturn: locate(copy)
        case .alertSecondButtonReturn:
            perform { try await model.removeMissingBookFileEntries(copy, request: request) }
        default: break
        }
    }

    static func missingFilesAlert(for title: String, copy: BookFileCopy) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Book Files Missing"
        let missing = copy.missingFiles.count
        let summary = missing == 1 ? "One saved file for “\(title)” is missing."
            : "\(missing.formatted()) saved files for “\(title)” are missing."
        alert.informativeText = "\(summary) Locate the files or remove their entries. Existing files stay on disk. If the files are on a disconnected drive, reconnect it and recheck."
        alert.addButton(withTitle: "Locate Files…")
        alert.addButton(withTitle: "Remove Missing Entries").hasDestructiveAction = true
        alert.addButton(withTitle: "Keep for Later").keyEquivalent = "\u{1b}"
        return alert
    }

    private func copyToDevice() {
        guard let copy = deviceCopy, let folder = Panels.openFolder(allowCreation: true) else { return }
        detail = .archive(.init(action: .bookDevice(request.book, copy, folder)))
    }

    private func repair(_ copy: BookFileCopy) {
        if let backup = Panels.openFolder() { detail = .archive(.init(action: .bookRepair(copy, backup))) }
    }
}
