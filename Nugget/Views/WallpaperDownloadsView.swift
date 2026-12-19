import SwiftUI

/// The wallpaper downloader, as its own page.
///
/// The desktop build puts this in a dialog behind a button on the PosterBoard
/// page (`gui/dialogs/wallpaper_downloader.py`): a source dropdown, a category
/// dropdown, a search box and a grid of cards, and clicking a card downloads the
/// `.tendies` and imports it into PosterBoard immediately.
///
/// A phone gets one wallpaper at a time instead of a grid: the card is the whole
/// page, a wallpaper shown whole over a blurred copy of itself, and a glass bar
/// at the bottom carries the name, the author and the download button. Swiping
/// up moves to the next entry. A grid of 108-point thumbnails made the
/// wallpapers themselves unreadable — the interesting part of a wallpaper is
/// what it looks like at full size — and the reference's tap-a-card-to-download
/// becomes an explicit button, because a card that is also the page should not
/// download something by accident while the user is just paging through.
///
/// What it does *not* do is deliver anything to the phone.  A download lands in
/// this app's container as an imported pack and appears on the PosterBoard page;
/// the write to the device is that page's Apply, exactly as a pack imported with
/// the document picker behaves.  `selection` is the PosterBoard page's own
/// selection object, so the pack is on screen the moment the user goes back.
struct WallpaperDownloadsView: View {
    /// The PosterBoard page's selection, owned by `RootView`.
    ///
    /// Passed in rather than reached for, because the import has to land in the
    /// same list the PosterBoard page reads — a download that only refreshed a
    /// local copy would show an empty pack list until something else reloaded it.
    @Binding var selection: PosterBoardSelection

    @State private var source: WallpaperSource = .all
    @State private var category: WallpaperCategory = .custom
    @State private var search = ""

    @State private var wallpapers: [Wallpaper] = []
    @State private var status = "Loading wallpapers…"
    @State private var statusTone: GoldenTone = .secondary
    @State private var error: String?
    @State private var loading = false
    /// The download in flight, by wallpaper id. One at a time, as in the
    /// reference: it frees the previews for the transfer and a second tap while
    /// a pack is coming down has nowhere to report itself.
    @State private var importing: String?

    /// The imported pack awaiting a Convert / Install-as-is answer.
    ///
    /// A pack that arrives by download is converted exactly like one that arrives
    /// through the PosterBoard page's picker — the reference asks on the way into
    /// the tendie list, wherever the file came from — so the same question is put
    /// here, through the same modifier.
    @State private var legacyPrompt: LegacyConvertPrompt?
    /// The device's iOS version, read once on appear for the same gate. Passed in
    /// nowhere else: this page only asks, and the apply decides.
    @State private var deviceVersion = ""
    /// Whether the sheet with the explanatory notes and the run log is up.
    ///
    /// They used to trail the grid in the page's own scroll view. The card is the
    /// page now, so they live behind the toolbar's info button instead of under a
    /// full-screen pager.
    @State private var showingAbout = false

    /// What the pager shows: the catalog, filtered.
    ///
    /// The reference's `_apply_search`, verbatim in behaviour — a substring match
    /// against the name **or** the author, case-insensitively, and an empty box
    /// meaning "no filter" rather than "nothing matches".
    private var visible: [Wallpaper] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !term.isEmpty else { return wallpapers }
        return wallpapers.filter {
            $0.name.lowercased().contains(term) || $0.author.lowercased().contains(term)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            controlsCard
            statusCard
            if error != nil { errorCard }
            if visible.isEmpty {
                emptyState
            } else {
                pager
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Download Wallpapers")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAbout = true
                } label: {
                    Image(systemName: "info.circle")
                }
                .accessibilityLabel("About and log")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Reload catalog")
                .disabled(loading || importing != nil)
            }
        }
        .sheet(isPresented: $showingAbout) { aboutSheet }
        // Reloading on the pair, not on either alone: "All" ignores the category
        // and a single Cowabunga request carries it, so `(source, category)` is
        // the smallest id that can actually change the answer.
        .task(id: LoadKey(source: source, category: category)) {
            await load()
        }
        // Read once, for the import-time question. `PosterBoardView` reads the
        // identity the same way — a lockdown call, so not in `body`.
        .task {
            deviceVersion = await DeviceIdentity.read().version
        }
        .legacyConvertPrompt($legacyPrompt, answer: answerLegacyPrompt)
    }

    // MARK: - Controls

    /// The reference's two dropdowns and its search box, in one row.
    ///
    /// The dropdowns are a `Menu` rather than two segmented pickers: the card is
    /// the page, every point the controls take comes off the wallpaper, and a
    /// menu row is one line where two segmented rows were two. It is also what
    /// the reference actually is — dropdowns, not segments.
    private var controlsCard: some View {
        HStack(spacing: 8) {
            filterMenu
            searchField
            if loading || importing != nil {
                ProgressView()
            }
        }
        .padding(10)
        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var filterMenu: some View {
        Menu {
            Picker("Source", selection: $source) {
                ForEach(WallpaperSource.allCases) { source in
                    Text(source.label).tag(source)
                }
            }
            // Only for Cowabunga, which is the only source that publishes
            // per-category catalogs. The reference keeps the dropdown on screen
            // and disables it; a menu cannot show a disabled section usefully,
            // so it is left out instead.
            if !source.categories.isEmpty {
                Picker("Category", selection: $category) {
                    ForEach(source.categories) { category in
                        Text(category.label).tag(category)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease")
                Text(filterTitle).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .font(.subheadline)
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        }
        .accessibilityLabel("Catalog source")
    }

    /// What the menu's chip reads: the source, and the category when it matters.
    private var filterTitle: String {
        source.categories.isEmpty ? source.label : "\(source.label) · \(category.label)"
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search name or author", text: $search)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .nativeKeyboardDone()
            if !search.isEmpty {
                Button {
                    search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
    }

    private var statusCard: some View {
        Text(status)
            .font(.footnote)
            .foregroundStyle(statusTone.nativeColor)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    private var errorCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Something went wrong", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.bold())
                .foregroundStyle(GoldenTone.error.nativeColor)
            if let error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var emptyState: some View {
        Group {
            if loading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if wallpapers.isEmpty {
                NativeNote("No wallpapers found. The catalogs are community-run and one of them may be down — the other source is still listed above.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                NativeNote(String(localized: "Nothing matches “\(search.trimmingCharacters(in: .whitespacesAndNewlines))”."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
    }

    // MARK: - Pager

    /// One wallpaper per page, swiped vertically.
    ///
    /// A `LazyVStack` rather than a `TabView`: a paged `TabView` keeps every page
    /// alive, and a few hundred animated previews decoded at full size is the
    /// whole catalog in memory. The lazy stack only builds the card on screen
    /// and its neighbours, and `.scrollTargetBehavior(.paging)` is what makes it
    /// snap one card at a time instead of scrolling like a feed.
    private var pager: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(visible) { wallpaper in
                    WallpaperCard(wallpaper: wallpaper,
                                  busy: importing == wallpaper.id,
                                  // The reference pauses every preview while a
                                  // pack downloads (`_pause_previews`) so the
                                  // transfer gets the CPU. Same here: the one bit
                                  // of shared state between the pager and the
                                  // download.
                                  paused: importing != nil,
                                  onDownload: { download(wallpaper) })
                        .containerRelativeFrame([.horizontal, .vertical])
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - About

    /// The notes and the run log, out of the page's way.
    private var aboutSheet: some View {
        NavigationStack {
            List {
                Section("About") {
                    NativeNote("A card downloads the wallpaper's `.tendies` pack and imports it into this app. It shows up on the PosterBoard page straight away; nothing is written to the device until you press Apply there.")
                    NativeNote(String(localized: "Upstream caps a selection at \(PosterBoardImports.descriptorLimit) descriptors, so an import past the cap is refused rather than silently dropped. Each pack is copied into this app — removing it on the PosterBoard page removes the copy, not the original file."))
                    NativeNote(String(localized: "Catalogs are cached for \(Int(WallpaperCatalog.catalogTTL / 60)) minutes; the reload button throws the cache away and asks again. Previews are cached until iOS reclaims them."))
                }
                RunLogCard()
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showingAbout = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Work

    private func load() async {
        loading = true
        error = nil
        status = "Loading wallpapers…"
        statusTone = .secondary
        let result = await WallpaperCatalog.load(source: source, category: category)
        wallpapers = result.wallpapers
        loading = false

        if result.wallpapers.isEmpty {
            status = result.failures.isEmpty ? "No wallpapers found" : "Failed to load wallpapers"
            statusTone = result.failures.isEmpty ? .secondary : .error
        } else {
            status = "\(result.wallpapers.count) wallpapers"
                + (result.failures.isEmpty ? "" : " (\(result.failures.joined(separator: "; ")))")
            statusTone = result.failures.isEmpty ? .secondary : .warning
        }
        // A source that failed while another answered is worth a line in the log
        // as well as in the status: the status is overwritten by the next action,
        // and the log is what the user can scroll back through.
        for failure in result.failures { RunLog.shared.append("Wallpapers: \(failure)") }
        RunLog.shared.append("Wallpapers: \(result.wallpapers.count) from "
            + "\(source.label)\(result.fromCache ? " (cached)" : "")")
    }

    /// Throw the cached catalogs away and ask the network — the toolbar button.
    private func reload() {
        for (requestSource, requestCategory) in source.requests {
            let category = requestCategory ?? (source == .cowabunga ? self.category : nil)
            try? FileManager.default.removeItem(
                at: WallpaperCatalog.catalogCacheURL(source: requestSource, category: category))
        }
        Task { await load() }
    }

    /// Download a pack and import it, in the reference's order: the transfer
    /// first, then the import, then the pack list refresh.
    private func download(_ wallpaper: Wallpaper) {
        guard importing == nil else { return }
        importing = wallpaper.id
        error = nil
        status = "Downloading \(wallpaper.name)…"
        statusTone = .secondary

        Task {
            defer { importing = nil }
            let file: URL
            do {
                file = try await WallpaperCatalog.download(wallpaper)
            } catch {
                fail("\(wallpaper.name) could not be downloaded: \(error.localizedDescription)")
                return
            }
            do {
                let existing = selection.tendies.reduce(0) { $0 + $1.descriptorCount }
                let pack = try PosterBoardImports.import(from: file)
                guard existing + pack.descriptorCount <= PosterBoardImports.descriptorLimit else {
                    PosterBoardImports.remove(pack)
                    throw GoldenNuggetError("\(pack.name) carries \(pack.descriptorCount) "
                        + "descriptor(s), which would take the selection to "
                        + "\(existing + pack.descriptorCount). PosterBoard's picker gets "
                        + "unusable past \(PosterBoardImports.descriptorLimit) — remove a pack "
                        + "on the PosterBoard page first.")
                }
                selection.loadFromDisk()
                status = "Imported \(wallpaper.name)"
                statusTone = .success
                RunLog.shared.append("Wallpapers: imported \(pack.name) (\(pack.summary)) "
                    + "from \(wallpaper.sourceLabel)")
                // Same question as on the PosterBoard page: the reference asks on
                // the way into the tendie list, not per import route.
                if let prompt = pack.legacyConvertPrompt(deviceVersion: deviceVersion) {
                    legacyPrompt = prompt
                }
            } catch {
                fail("Could not import \(wallpaper.name): \(error.localizedDescription)")
            }
            // The copy in `PosterBoardImports` is the one that is kept; this is
            // the transfer's scratch file, in the temporary directory.
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func fail(_ message: String) {
        error = message
        status = "Import failed"
        statusTone = .error
        RunLog.shared.append("Wallpapers: \(message)")
    }

    /// Store the Convert / Install-as-is answer for a downloaded pack.
    ///
    /// `settingAutoConvert` persists it, so the PosterBoard page's apply reads it
    /// without this page and the selection only has to be refreshed for the pack
    /// list to show.
    private func answerLegacyPrompt(_ prompt: LegacyConvertPrompt, _ convert: Bool) {
        legacyPrompt = nil
        _ = prompt.pack.settingAutoConvert(convert)
        selection.loadFromDisk()
        RunLog.shared.append(convert
            ? "Wallpapers: \(prompt.pack.name) will be converted to the modern format on Apply "
                + "(legacy: \(prompt.families.joined(separator: ", ")))."
            : "Wallpapers: \(prompt.pack.name) stays in its original legacy format "
                + "(\(prompt.families.joined(separator: ", "))).")
    }
}

/// The pair a catalog request is keyed by.
private struct LoadKey: Hashable {
    let source: WallpaperSource
    let category: WallpaperCategory
}

/// One catalog entry, as a page: the wallpaper shown whole over a blurred copy
/// of itself, with a glass bar at the bottom.
///
/// The bar is the page's only control surface, so it carries everything a card
/// used to: the name, the byline (author, or the source when the catalog has no
/// author) and the download. Native Liquid Glass (`.glassEffect`) rather than a
/// material: the wallpaper behind it is the point, and the system's glass is
/// what stays legible over both a white and a black one without a scrim.
private struct WallpaperCard: View {
    let wallpaper: Wallpaper
    let busy: Bool
    let paused: Bool
    let onDownload: () -> Void

    @State private var frames: WallpaperFrames?
    @State private var failed = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(uiColor: .secondarySystemGroupedBackground)
            preview
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if busy {
                Color.black.opacity(0.25)
                    .allowsHitTesting(false)
            }
            downloadBar
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .task(id: wallpaper.previewURL) { await loadPreview() }
    }

    @ViewBuilder
    private var preview: some View {
        if let frames {
            ZStack {
                // The blurred copy is the first frame, always: it exists to
                // fill the bands a wallpaper leaves on a card that is not its
                // shape, and a backdrop that redrew per frame would double the
                // decoding work for a difference nobody can see through a blur.
                backdrop(frames.images.first)
                if frames.isAnimated, !paused {
                    TimelineView(.animation) { context in
                        foreground(frames.frame(at: context.date.timeIntervalSinceReferenceDate))
                    }
                } else {
                    foreground(frames.images.first)
                }
            }
        } else if failed {
            Image(systemName: "photo.badge.exclamationmark")
                .font(.title)
                .foregroundStyle(.tertiary)
        } else {
            ProgressView()
        }
    }

    /// A filling, blurred copy of the wallpaper behind the real one.
    ///
    /// The card is one screen tall and a wallpaper is taller than it is wide, so
    /// a fit-in-card image leaves bands at the sides. Filling them with the
    /// wallpaper's own colours keeps a portrait wallpaper feeling full-bleed
    /// while the image itself stays uncropped.
    ///
    /// The overlay is what keeps the overfill from mattering: a `scaledToFill`
    /// image reports a size larger than its container in one axis, and as a
    /// plain `ZStack` child it would stretch the card past its page and draw
    /// over the neighbours. An overlay takes the `Color`'s exact size for
    /// layout, and the card's clip shape then cuts the overflow.
    @ViewBuilder
    private func backdrop(_ image: UIImage?) -> some View {
        if let image {
            Color.clear
                .overlay {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 40, opaque: true)
                        .opacity(0.6)
                }
        }
    }

    /// The whole wallpaper, uncropped: the reference's `KeepAspectRatio`, and the
    /// reason the card exists at full size.
    @ViewBuilder
    private func foreground(_ image: UIImage?) -> some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
        }
    }

    /// The glass insert: name over byline on the left, download on the right.
    private var downloadBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(wallpaper.name)
                    .font(.headline)
                    .lineLimit(2)
                Text(wallpaper.byline)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(action: onDownload) {
                Group {
                    if busy {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.down").font(.headline)
                    }
                }
                .frame(width: 26, height: 26)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .disabled(busy)
            .accessibilityLabel(busy ? "Downloading \(wallpaper.name)"
                                     : "Download \(wallpaper.name)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(12)
    }

    private func loadPreview() async {
        guard frames == nil, !failed, let url = wallpaper.previewURL else { return }
        guard let data = await WallpaperCatalog.preview(for: url) else {
            failed = true
            return
        }
        frames = await WallpaperFrameDecoder.decode(data)
        if frames == nil { failed = true }
    }
}
