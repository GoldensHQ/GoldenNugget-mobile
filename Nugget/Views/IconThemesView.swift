import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Minimuxer
import DeviceGatewayAPI

/// The Icon Themes page: the WebClip themer's list, editor and pack importers.
///
/// The reference's page (`src/gui/ios/icon_themes.py`) has three actions and a
/// card list: Add Icon, Download Icon Packs and Apps on iPhone. All three are
/// here:
///
///   * **Add Icon / Import Icon Pack / Download Icon Packs** edit the same
///     persistent store the desktop's `IconThemesTweak` holds, and the home
///     page's single Apply delivers it as HomeDomain WebClip payloads.
///   * **Apps on iPhone** lists the device's installed apps through the
///     gateway's `installedApps()` (installation_proxy) and pre-fills the Add
///     sheet with the chosen bundle id and display name. The desktop also draws
///     each app's icon; the gateway exposes no SpringBoard icon service, so the
///     rows carry the name, bundle id and version instead.
struct IconThemesView: View {
    @ObservedObject private var store = IconThemesStore.shared

    @State private var sheet: IconSheet?
    /// A picked app waiting for the apps sheet to finish dismissing. A sheet
    /// cannot be replaced from inside itself reliably, so the pick is handed
    /// over in `onDismiss`.
    @State private var pendingAdd: AddIconPrefill?
    @State private var showPackImporter = false
    @State private var confirmReset = false
    @State private var renaming: IconTheme?
    @State private var renameText = ""
    @State private var status: String?
    @State private var statusTone: GoldenTone = .secondary

    /// A folder (an unzipped `.theme`) or an archive. `.data` keeps packs with
    /// an unusual extension selectable; the importer says what went wrong.
    private let packTypes: [UTType] = [.folder, .zip, .data]

    var body: some View {
        List {
            Section {
                NativeNote("Theme a home screen icon with a custom image and label without jailbreaking. Tapping the icon still opens the real app. WebClips are \"Add to Home Screen\" shortcuts, so existing icon shortcuts stay untouched — remove disabled apps before theming to avoid collisions.")
            }

            themesSection

            Section {
                Button {
                    sheet = .add(nil)
                } label: {
                    Label("Add Icon", systemImage: "plus.app")
                }
                Button {
                    sheet = .apps
                } label: {
                    Label("Apps on iPhone", systemImage: "iphone")
                }
                Button {
                    sheet = .packs
                } label: {
                    Label("Download Icon Packs", systemImage: "square.and.arrow.down.on.square")
                }
                Button {
                    showPackImporter = true
                } label: {
                    Label("Import Icon Pack", systemImage: "folder.badge.plus")
                }
                Button(role: .destructive) {
                    confirmReset = true
                } label: {
                    Label("Reset Icon Themes", systemImage: "arrow.counterclockwise")
                }
                .disabled(store.themes.isEmpty && store.pendingResetFolders.isEmpty)
            } footer: {
                NativeNote("Icons are kept in Documents/IconThemes. Apply on the home page installs them; a reset removes the themed icons on the next apply.")
            }

            if let status {
                Section {
                    Text(status)
                        .foregroundStyle(statusTone.nativeColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            RunLogCard()
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Icon Themes")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $sheet, onDismiss: {
            if let pendingAdd {
                self.pendingAdd = nil
                sheet = .add(pendingAdd)
            }
        }) { presented in
            switch presented {
            case .add(let prefill):
                AddIconThemeSheet(prefill: prefill)
            case .apps:
                InstalledAppsSheet { app in
                    pendingAdd = AddIconPrefill(bundleID: app.bundleID,
                                                displayName: app.name,
                                                preset: true)
                }
            case .packs:
                IconPackBrowserSheet()
            }
        }
        .fileImporter(isPresented: $showPackImporter, allowedContentTypes: packTypes) { result in
            importPack(result)
        }
        .alert("Reset Icon Themes", isPresented: $confirmReset) {
            Button("Cancel", role: .cancel) {}
            Button("Reset Themes", role: .destructive) { resetThemes() }
        } message: {
            Text("Remove all icon themes from GoldenNugget? The themed home-screen icons will be reset on the next apply.")
        }
        .alert("Label", isPresented: renameBinding) {
            TextField("Custom label (empty hides it)", text: $renameText)
            Button("Save") {
                if let renaming { store.updateDisplayName(renameText, for: renaming.bundleID) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: {
            Text("The label shown under the icon. Leave it empty to hide the label.")
        }
    }

    // MARK: - Sections

    private var themesSection: some View {
        Section {
            if store.themes.isEmpty {
                ContentUnavailableView("No icon themes yet",
                                       systemImage: "app.badge",
                                       description: Text("Add an icon or import a pack; Apply on the home page installs them."))
            } else {
                ForEach(store.themes) { theme in
                    row(theme)
                        .swipeActions {
                            Button(role: .destructive) {
                                store.remove(bundleID: theme.bundleID)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .contextMenu {
                            Button {
                                renameText = theme.displayName
                                renaming = theme
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                store.remove(bundleID: theme.bundleID)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                }
            }
            if !store.pendingResetFolders.isEmpty {
                NativeNote(String(localized: "\(store.pendingResetFolders.count) themed WebClip(s) will be removed on the next apply."))
            }
        } header: {
            Text("Themed apps")
        } footer: {
            NativeNote("One WebClip per app. Adding the same app again replaces its icon; a pack can add many at once.")
        }
    }

    private func row(_ theme: IconTheme) -> some View {
        HStack(spacing: 12) {
            IconThumbnail(path: theme.iconPath)
            VStack(alignment: .leading, spacing: 2) {
                Text(theme.displayName.isEmpty
                     ? String(localized: "No label")
                     : theme.displayName)
                    .font(.body)
                Text(theme.bundleID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            renameText = theme.displayName
            renaming = theme
        }
    }

    private var renameBinding: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    }

    // MARK: - Actions

    private func importPack(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            // The importer hands back a security-scoped URL and the archive is
            // read on this side of the boundary, so the scope stays open for
            // the whole unpack.
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let imported = try store.importPack(from: url)
                if imported.added == 0 {
                    status = String(localized: "No icons found in \(imported.sourceName).")
                    statusTone = .warning
                } else if imported.skipped.isEmpty {
                    status = String(localized: "Imported \(imported.added) icon(s) from \(imported.sourceName).")
                    statusTone = .success
                } else {
                    status = String(localized: "Imported \(imported.added) icon(s) from \(imported.sourceName); \(imported.skipped.count) bundle(s) skipped.")
                    statusTone = .warning
                }
            } catch {
                status = error.localizedDescription
                statusTone = .error
            }
        case .failure(let error):
            status = error.localizedDescription
            statusTone = .error
        }
    }

    private func resetThemes() {
        store.resetAll()
        status = "Icon themes cleared. Apply on the home page to remove the themed icons from the device."
        statusTone = .primary
    }
}

/// Which sheet the page is showing. One enum rather than several boolean
/// modifiers: stacked `.sheet` modifiers on the same view shadow each other.
private enum IconSheet: Identifiable {
    case add(AddIconPrefill?)
    case apps
    case packs

    var id: String {
        switch self {
        case .add: return "add"
        case .apps: return "apps"
        case .packs: return "packs"
        }
    }
}

/// What the Add sheet starts with when an app was picked from the device list.
private struct AddIconPrefill: Equatable {
    let bundleID: String
    let displayName: String
    /// The reference's `preset` mode: the bundle id came from the device and is
    /// not edited by hand.
    let preset: Bool
}

/// The icon image a store path points at, in a home-screen-sized tile.
private struct IconThumbnail: View {
    let path: String

    var body: some View {
        Group {
            if let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.quaternary)
                    .overlay(
                        Image(systemName: "photo")
                            .foregroundStyle(.secondary)
                    )
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// The Add Icon sheet: bundle id, optional label, one image.
///
/// The reference's `IconThemeDialog`, including its preset mode: a bundle id
/// picked from the installed-app list is shown read-only and the label starts
/// as the app's display name.
private struct AddIconThemeSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let preset: Bool

    @State private var bundleID: String
    @State private var label: String
    @State private var iconData: Data?
    @State private var iconPreview: UIImage?
    @State private var showImporter = false
    @State private var errorText: String?

    init(prefill: AddIconPrefill? = nil) {
        preset = prefill?.preset ?? false
        _bundleID = State(initialValue: prefill?.bundleID ?? "")
        _label = State(initialValue: prefill?.displayName ?? "")
    }

    private var valid: Bool {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && IconTheme.isValidBundleIdentifier(trimmed) && iconData != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("App") {
                    TextField("App Bundle ID", text: $bundleID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .disabled(preset)
                    TextField("Label", text: $label)
                    NativeNote(preset
                        ? "Picked from your iPhone: \(bundleID). Type a custom label or leave it empty to hide it."
                        : "The bundle id is the identifier the app icon uses under the hood, for example com.apple.mobilesafari.")
                }
                Section("Icon") {
                    HStack(spacing: 12) {
                        Group {
                            if let iconPreview {
                                Image(uiImage: iconPreview)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(.quaternary)
                                    .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
                            }
                        }
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Button("Choose Image") { showImporter = true }
                    }
                }
                if let errorText {
                    Section {
                        Text(errorText).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Add Icon Theme")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        do {
                            try IconThemesStore.shared.add(bundleID: bundleID,
                                                           displayName: label,
                                                           iconData: iconData ?? Data())
                            dismiss()
                        } catch {
                            errorText = error.localizedDescription
                        }
                    }
                    .disabled(!valid)
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.image]) { result in
                pick(result)
            }
        }
    }

    private func pick(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                guard let image = UIImage(data: data) else {
                    errorText = "That file is not an image this app can read."
                    return
                }
                iconData = data
                iconPreview = image
                errorText = nil
            } catch {
                errorText = error.localizedDescription
            }
        case .failure(let error):
            errorText = error.localizedDescription
        }
    }
}

/// The installed-app picker: the reference's `AppListExportDialog` without the
/// per-app icon artwork (the gateway has no SpringBoard icon service).
///
/// It reads the device's `installation_proxy` list through the gateway, lets
/// the user filter by name or bundle id, hands the picked app back, and can
/// export the whole list as the same `[{bundle_id, display_name, version}]`
/// JSON the desktop writes.
private struct InstalledAppsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let pick: (DeviceAppInfo) -> Void

    @State private var apps: [DeviceAppInfo] = []
    @State private var status: String?
    @State private var loading = false
    @State private var search = ""
    @State private var exportDocument: AppsJSONDocument?
    @State private var showExporter = false

    private var visible: [DeviceAppInfo] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !term.isEmpty else { return apps }
        return apps.filter {
            $0.name.lowercased().contains(term) || $0.bundleID.lowercased().contains(term)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Loading installed apps…").foregroundStyle(.secondary)
                    }
                }
                if let status {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(visible) { app in
                    Button {
                        pick(app)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name)
                                .foregroundStyle(.primary)
                            Text(app.bundleID)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if !app.version.isEmpty {
                                Text("Version \(app.version)")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .searchable(text: $search, prompt: "Filter by name or bundle id")
            .navigationTitle("Apps on iPhone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        export()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(apps.isEmpty)
                    .accessibilityLabel("Export app list as JSON")
                }
            }
            .fileExporter(isPresented: $showExporter, document: exportDocument,
                          contentType: .json, defaultFilename: "apps") { _ in }
            .task { await load() }
        }
    }

    private func load() async {
        guard let gateway = Minimuxer.shared().simpleIDeviceGateway else {
            status = String(localized: "No device connection is available. Connect the device and try again.")
            return
        }
        loading = true
        defer { loading = false }
        do {
            apps = try await gateway.installedApps()
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            if apps.isEmpty {
                status = String(localized: "The device reported no installed apps.")
            }
        } catch {
            status = String(localized: "Could not read the installed apps: \(error.localizedDescription)")
        }
    }

    private func export() {
        let rows = apps.map {
            ["bundle_id": $0.bundleID, "display_name": $0.name, "version": $0.version]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rows,
                                                    options: [.prettyPrinted, .sortedKeys]) else { return }
        exportDocument = AppsJSONDocument(data: data)
        showExporter = true
    }
}

/// The smallest `FileDocument` that writes one JSON blob.
private struct AppsJSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// The online icon-pack browser: the reference's `IconPackDownloaderDialog`.
///
/// It fetches the Cowabunga explore repository's `icon-themes.json`, lists the
/// packs with their preview images, and imports a downloaded ZIP into the same
/// store the page shows. Nothing is delivered here; the home page's Apply is.
private struct IconPackBrowserSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = IconThemesStore.shared

    @State private var packs: [DownloadableIconPack] = []
    @State private var loading = false
    @State private var status: String?
    @State private var statusTone: GoldenTone = .secondary
    @State private var downloading: String?
    @State private var search = ""

    private var visible: [DownloadableIconPack] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !term.isEmpty else { return packs }
        return packs.filter {
            $0.name.lowercased().contains(term) || $0.author.lowercased().contains(term)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Loading icon packs…").foregroundStyle(.secondary)
                    }
                }
                if let status {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(statusTone.nativeColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(visible) { pack in
                    row(pack)
                }
            }
            .searchable(text: $search, prompt: "Search icon packs")
            .navigationTitle("Download Icon Packs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await load() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(loading || downloading != nil)
                    .accessibilityLabel("Reload catalog")
                }
            }
            .task { await load() }
        }
    }

    private func row(_ pack: DownloadableIconPack) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: pack.previewURL) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                case .failure:
                    placeholder
                default:
                    placeholder.overlay(ProgressView().controlSize(.small))
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(pack.name).font(.headline)
                let byline = [pack.author, pack.version.isEmpty ? nil : "v\(pack.version)"]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !byline.isEmpty {
                    Text(byline).font(.caption).foregroundStyle(.secondary)
                }
                if !pack.details.isEmpty {
                    Text(pack.details)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if downloading == pack.id {
                ProgressView().controlSize(.small)
            } else {
                Button("Download") { download(pack) }
                    .buttonStyle(.borderless)
                    .disabled(downloading != nil)
            }
        }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(.quaternary)
            .overlay(Image(systemName: "paintbrush").foregroundStyle(.secondary))
    }

    private func load() async {
        loading = true
        defer { loading = false }
        status = nil
        do {
            packs = try await IconPackCatalog.fetch()
            if packs.isEmpty {
                status = String(localized: "The catalog has no icon packs right now.")
                statusTone = .secondary
            }
        } catch {
            status = error.localizedDescription
            statusTone = .error
        }
    }

    private func download(_ pack: DownloadableIconPack) {
        downloading = pack.id
        status = String(localized: "Downloading \"\(pack.name)\"…")
        statusTone = .secondary
        Task { @MainActor in
            defer { downloading = nil }
            let temporary = FileManager.default.temporaryDirectory
                .appendingPathComponent("icon-pack-downloads", isDirectory: true)
            do {
                let zip = try await IconPackCatalog.download(pack, to: temporary)
                defer { try? FileManager.default.removeItem(at: zip) }
                let imported = try store.importPack(from: zip)
                if imported.added == 0 {
                    status = String(localized: "No icons found in \"\(pack.name)\".")
                    statusTone = .warning
                } else {
                    status = String(localized: "Imported \(imported.added) icon(s) from \"\(pack.name)\".")
                    statusTone = .success
                }
            } catch {
                status = error.localizedDescription
                statusTone = .error
            }
        }
    }
}
