import SwiftUI
import Minimuxer

/// Media backup and restore.
///
/// The native path uses the photo-library permission: it copies new and changed
/// assets into this app's container and writes the stored copies back as new
/// assets. Every apply backs up incrementally, so the manual button is just a
/// way to do it between runs.
struct MediaView: View {
    @AppStorage("Media.deleteBeforeRestore") private var deleteBeforeRestore = false
    @State private var busy = false
    @State private var lines: [String] = []
    @State private var error: String?
    @State private var confirmDeleteRestore = false

    private var free: Int64 { PhotoMediaBackup.containerFreeBytes() }

    /// Whether the store holds anything — computed once per load or action.
    @State private var hasStoredFiles = false

    private func loadManifest() {
        PhotoMediaBackup.ensureService()
        hasStoredFiles = storeHasFiles()
    }

    /// From the filesystem rather than from the manifest alone: a backup that
    /// was interrupted, or files left by an earlier build, are real data that
    /// "Empty" must still be able to remove.
    private func storeHasFiles() -> Bool {
        let fm = FileManager.default
        guard let walker = fm.enumerator(atPath: AppPaths.mediaStore.path) else { return false }
        for case let name as String in walker
            where name.hasSuffix(".photopartial") { return true }
        if (try? PhotoMediaBackup.read().entries.isEmpty) == false { return true }
        return false
    }

    var body: some View {
        List {
            mediaSection
            if !lines.isEmpty { logSection }
            if let error { errorSection(error) }
        }
        .listStyle(.insetGrouped)
        .task { loadManifest() }
        .navigationTitle("Media")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Delete all photos and restore from backup?",
            isPresented: $confirmDeleteRestore, titleVisibility: .visible
        ) {
            Button("Delete Photos and Restore", role: .destructive) {
                Task { await restoreToPhotos() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("A backup runs first. All photos and videos are deleted from the phone only after every library item is backed up, then the stored copies are restored.")
        }
    }

    private var mediaSection: some View {
        Section("Media backup") {
            NativeNote("Uses the iOS photo-library permission. Every apply adds new and changed photos and videos to this app's container; nothing is removed from the library. Restore creates new assets from the stored copies.")
            NativeNote("Free in the container: \(bytes(free)).")
            Button {
                Task { await backupPhotos() }
            } label: {
                Label("Back up photo library", systemImage: "arrow.down.doc.fill")
            }
            .disabled(busy)
            Button {
                if deleteBeforeRestore {
                    confirmDeleteRestore = true
                } else {
                    Task { await restoreToPhotos() }
                }
            } label: {
                Label("Restore to Photos", systemImage: "arrow.up.doc.fill")
            }
            .disabled(busy || !hasStoredFiles)
            Toggle(isOn: $deleteBeforeRestore) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Delete all photos before restore")
                        .foregroundStyle(deleteBeforeRestore ? Color.red : Color.primary)
                    NativeNote("Runs a backup first, checks every library item is backed up, deletes all photos and videos from the phone, then restores the stored copies.")
                }
            }
            Button(role: .destructive) {
                Task {
                    await run {
                        try PhotoMediaBackup.clear()
                        loadManifest()
                        lines.append("Local media store emptied.")
                    }
                }
            } label: {
                Label("Empty the local store", systemImage: "trash")
            }
            .disabled(busy || !hasStoredFiles)
            NativeSafetyNote("Emptying the store is only safe once the copies are back in the photo library and verified there.")
        }
    }

    private var logSection: some View {
        Section("Log") {
            ForEach(lines.suffix(40), id: \.self) { line in
                Text(line)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func errorSection(_ error: String) -> some View {
        Section("Failed") {
            NativeSafetyNote(error)
        }
    }

    // MARK: - Actions

    /// Incremental native backup, the same operation every apply performs.
    private func backupPhotos() async {
        await run {
            _ = try await PhotoMediaBackup.backup { line in
                Task { @MainActor in lines.append(line) }
            }
            loadManifest()
        }
    }

    /// Restore through the photo-library permission. When enabled, the backup
    /// runs first and the library is deleted only after it is verified.
    private func restoreToPhotos() async {
        await run {
            try await PhotoMediaBackup.restore(deletingExisting: deleteBeforeRestore) { line in
                Task { @MainActor in lines.append(line) }
            }
            loadManifest()
        }
    }

    /// One place for the busy flag, the log and the error, so no action can end
    /// up half-updating them.
    private func run(_ body: @escaping () async throws -> Void) async {
        busy = true
        error = nil
        do {
            try await body()
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }

    private func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
}
