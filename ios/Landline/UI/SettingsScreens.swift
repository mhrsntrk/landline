import SwiftUI

// The app-wide settings, and the screens that arrange the key bar.
//
// Everything here is drawn in the world the host sheet already established: a
// `SettingHeader`, `SummaryRow`s that state a value, hairline-delimited rows,
// micro-caps annotation, and a measured column on the right that says what the
// thing actually does. Nothing new is invented.

// MARK: - Settings

/// The app's first app-wide settings screen.
///
/// It exists as a level because the distinction it draws is the one the user has
/// to hold: what belongs to a machine (palette, font, tmux leader) is edited on
/// the machine, and what belongs to the thumb is edited once, here. Both
/// settings on it are thumb settings, and both are shown as what they produce
/// rather than described: the key bar draws itself, and the scroll speed states
/// the travel one notch costs.
struct SettingsView: View {
    /// A push in compact width, where this screen sits on the index's stack,
    /// and the root of a sheet in regular width, where the index is a sidebar
    /// and there is nothing behind this to go back to.
    var leading: HeaderLeading = .back

    @Environment(SettingsStore.self) private var settings
    @Environment(\.openURL) private var openURL

    @State private var route: Route?

    enum Route: String, Hashable { case keyBar, snippets, purchase }

    var body: some View {
        SettingScreen(title: "SETTINGS", annotation: "APP-WIDE / EVERY HOST", leading: leading) {
            proseText("These apply to every machine. What differs between machines, like the palette, the font and the tmux leader, is set on the host itself.")
                .llProse()
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, Theme.Metric.grid * 3)

            SummaryRow(label: "KEY BAR", value: keyCount, detail: layoutNote) {
                route = .keyBar
            }
            Hairline()

            // The row names the setting; this states it. A settings index with
            // one entry and nothing else on it is a tap that answers no
            // question, and the bar drawn as itself is the whole answer — the
            // same device the font screen uses for its specimen.
            VStack(alignment: .leading, spacing: Theme.Metric.grid * 2) {
                MicroLabel("AS THE TERMINAL WILL DRAW IT")
                KeyBar(keys: settings.resolvedKeyBar,
                       ctrlLatched: .constant(false),
                       altLatched: .constant(false),
                       leaderLatched: .constant(false),
                       leaderByte: 0x02,
                       send: nil)
                    // Cancels the page gutter: the bar is furniture that runs
                    // edge to edge, and inset it would read as a card.
                    .padding(.horizontal, -Theme.Metric.gutter)
            }
            .padding(.top, Theme.Metric.grid * 4)
            .padding(.bottom, Theme.Metric.grid * 6)

            Hairline()
            SummaryRow(label: "SNIPPETS", value: snippetCount, detail: nil) {
                route = .snippets
            }
            Hairline()
            scrollSpeed
            Hairline()
            AttentionNoticeToggle()
            Hairline()
            OpenLastToggle()
            Hairline()
            SummaryRow(label: "PURCHASE", value: "VIEW", detail: nil) {
                route = .purchase
            }
            Hairline()
            // Always here, unlike the system prompt, which iOS shows at most
            // three times a year and may not show at all.
            SummaryRow(label: "RATE LANDLINE", value: "APP STORE", detail: nil) {
                openURL(RatingPrompt.writeReviewURL)
            }
        }
        .navigationDestination(item: $route) { destination in
            switch destination {
            case .keyBar: KeyBarSettingsView()
            case .snippets: SnippetSettingsView()
            case .purchase: PurchaseScreen()
            }
        }
        .task {
            if DemoSeed.opensKeyBar { route = .keyBar }
            if DemoSeed.opensSnippets { route = .snippets }
        }
    }

    private var keyCount: String {
        let count = settings.resolvedKeyBar.count
        return "\(count) \(count == 1 ? "KEY" : "KEYS")"
    }

    private var layoutNote: String? {
        settings.isDefaultKeyBar ? "DEFAULT" : "CUSTOM"
    }

    private var snippetCount: String {
        let count = settings.snippets.count
        guard count > 0 else { return "NONE" }
        return "\(count) SAVED"
    }

    // MARK: Scroll speed
    //
    // Five steps on one line, not a slider and not a screen of its own. A slider
    // sets a number nobody can predict the feel of, and a second level would put
    // a tap between the setting and the swipe that judges it. Set it, leave,
    // swipe, come back: the change is live on the next gesture.

    private var scrollSpeed: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.grid * 3) {
            HStack(spacing: Theme.Metric.grid * 2) {
                MicroLabel("SCROLL SPEED")
                Spacer(minLength: Theme.Metric.grid * 2)
                Text(settings.scrollSpeed.label)
                    .llValue(Theme.inkBright)
                if let note = settings.scrollSpeed.endpointNote {
                    MicroLabel(note).llMeasuredColumn()
                }
            }

            HStack(spacing: Theme.Metric.grid * 2) {
                ForEach(TerminalScrollSpeed.allCases) { step in
                    speedCell(step)
                }
            }

            // The setting stated as the measurement it is, on the tick scale's
            // own terms: one notch per so many lines of finger travel.
            MicroLabel(settings.scrollSpeed.travelNote)

            proseText("A swipe over the terminal sends wheel notches to whatever is running there, and a higher setting sends more of them for the same travel. This is the setting for tmux, `less` and anything else reading the mouse. A plain shell scrolls its own scrollback and ignores it.")
                .llProse()
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, Theme.Metric.grid * 4)
        .padding(.bottom, Theme.Metric.grid * 4)
    }

    private func speedCell(_ step: TerminalScrollSpeed) -> some View {
        let selected = settings.scrollSpeed == step
        return Button {
            withAnimation(Theme.Motion.state) { settings.setScrollSpeed(step) }
        } label: {
            Text(step.label)
                .llFont(.value)
                .foregroundStyle(selected ? Theme.inkBright : Theme.ink)
                .frame(maxWidth: .infinity)
                .frame(height: Theme.Metric.hitTarget)
                .background(selected ? Theme.raised : Color.clear)
                .overlay {
                    Rectangle().strokeBorder(selected ? Theme.accent : Theme.rule,
                                             lineWidth: selected ? 1 : 0.5)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("scroll speed \(step.label)"))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Key bar

/// The row, in order, with the ordering as the point.
///
/// A `List` rather than the `ScrollView` every other setting screen uses,
/// because this is the one screen whose content is rearranged: `onMove` is what
/// makes a drag work, and it only exists on `List`. Everything visible is still
/// this world's — plain style, hidden separators, our own hairlines, `ground`
/// row backgrounds — so it reads as the index, not as a settings app.
///
/// Reorder is a long-press drag and nothing else. It used to be offered twice,
/// with a ▲ ▼ pair in every row as well, on the argument that buttons work
/// one-handed. What that actually bought was three controls per row competing
/// for a thumb, and the annotation now says the row can be held, which is the
/// part that was missing.
struct KeyBarSettingsView: View {
    @Environment(SettingsStore.self) private var settings

    @State private var route: Route?

    enum Route: Hashable {
        case catalog
        /// nil adds a new custom key; an id edits that slot, catalog or custom.
        case key(UUID?)
    }

    var body: some View {
        VStack(spacing: 0) {
            specimen
            if settings.keyBar.isEmpty { empty } else { list }
        }
        .background(Theme.panel)
        .safeAreaInset(edge: .top, spacing: 0) {
            SettingHeader(title: "KEY BAR", annotation: annotation)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { actions }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $route) { destination($0) }
        .task {
            if DemoSeed.opensCustomKey { route = .key(nil) }
            if DemoSeed.opensCatalog { route = .catalog }
            // The attach key, because it is the one that ships wearing an icon.
            if DemoSeed.opensKeyAppearance {
                route = settings.keyBar.first { $0.catalogID == "file.attach" }.map { .key($0.id) }
            }
        }
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .catalog:
            KeyBarCatalogView()
        case .key(let id):
            KeyBarKeyView(editing: id)
        }
    }

    private var annotation: String {
        let count = settings.keyBar.count
        return "\(count) \(count == 1 ? "KEY" : "KEYS") / HOLD A ROW TO REORDER"
    }

    // MARK: Specimen
    //
    // The font screen's device: the setting drawn as the thing it produces. A
    // list of key names does not answer "is my thumb going to land on the right
    // one", and the actual bar does.

    private var specimen: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.grid * 2) {
            MicroLabel("AS THE TERMINAL WILL DRAW IT")
                .padding(.horizontal, Theme.Metric.gutter)
            // At rest, because the label above it says this is what the terminal
            // will draw. A latched cell here would read as a live setting.
            KeyBar(keys: settings.resolvedKeyBar,
                   ctrlLatched: .constant(false),
                   altLatched: .constant(false),
                   leaderLatched: .constant(false),
                   leaderByte: 0x02,
                   send: nil)
        }
        .padding(.top, Theme.Metric.grid * 3)
        .padding(.bottom, Theme.Metric.grid * 3)
        .background(Theme.panel)
        .overlay(alignment: .bottom) { Hairline() }
    }

    // MARK: Rows

    private var list: some View {
        List {
            ForEach(Array(settings.keyBar.enumerated()), id: \.element.id) { index, key in
                row(key, at: index)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Theme.ground)
                    .overlay(alignment: .bottom) { Hairline() }
                    .deleteDisabled(true)
            }
            // Long-press drag, and the only way to reorder. Not in edit mode:
            // an active `List` draws a grey system grip on every row, which is
            // precisely the iOS chrome this world refuses (DESIGN.md). What
            // says a row can be dragged is the annotation under the title.
            .onMove { settings.move(fromOffsets: $0, toOffset: $1) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.ground)
        .environment(\.defaultMinListRowHeight, Theme.Metric.rowHeight)
    }

    private func row(_ key: KeyBarKey, at index: Int) -> some View {
        HStack(spacing: Theme.Metric.grid * 3) {
            // Position in the row, because position is the setting.
            Text(String(format: "%02d", index + 1))
                .llValue(Theme.inkMuted)
                .llMeasuredColumn()

            // The cell as the bar prints it, at the width the bar gives it,
            // icon and all: this column answers "which key is this" and a word
            // where the bar draws a glyph does not answer it.
            Group {
                if let resolved = key.resolved {
                    KeyCellLabel(key: resolved)
                } else {
                    Text("?")
                }
            }
            .llFont(.micro)
            .tracking(0.8)
            .foregroundStyle(key.resolved == nil ? Theme.alertText : Theme.inkBright)
            .lineLimit(1)
            .frame(width: 40, height: 28)
            .overlay { Rectangle().strokeBorder(Theme.rule, lineWidth: 0.5) }

            VStack(alignment: .leading, spacing: 1) {
                Text(key.settingsName)
                    .llValue()
                    .lineLimit(1)
                    .truncationMode(.tail)
                // Every row opens an editor now, so every row carries the mark
                // that says so. What is behind it differs: a custom key can
                // change what it sends, a catalog key only how it looks.
                MicroLabel(key.isCustom ? "CUSTOM / \(key.settingsDetail) \u{203A}"
                                        : "\(key.settingsDetail) \u{203A}",
                           color: key.resolved == nil ? Theme.alertText : Theme.inkMuted)
                    .llMeasuredColumn()
                    .lineLimit(1)
            }

            Spacer(minLength: Theme.Metric.grid)

            glyph("\u{00D7}", label: "remove", tint: Theme.alertText) {
                settings.remove(id: key.id)
            }
        }
        .padding(.horizontal, Theme.Metric.gutter)
        .padding(.vertical, Theme.Metric.grid * 2)
        .frame(minHeight: Theme.Metric.rowHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { route = .key(key.id) }
        .accessibilityElement(children: .contain)
    }

    private func glyph(
        _ mark: String,
        label: String,
        enabled: Bool = true,
        tint: Color = Theme.ink,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(mark)
        }
        .buttonStyle(SquareGlyphButtonStyle(tint: tint))
        .disabled(!enabled)
        .accessibilityLabel(Text(label))
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.grid * 4) {
            MicroLabel("NO KEYS")
            proseText("The bar is empty, so the terminal keeps its full height. Add a key, or reset to the default row.")
                .llProse()
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Metric.gutter)
        .padding(.top, Theme.Metric.grid * 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.ground)
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: Theme.Metric.grid * 3) {
                Button("+ ADD KEY") { route = .catalog }
                    .buttonStyle(InstrumentButtonStyle(emphasis: .primary))
                Button("+ CUSTOM") { route = .key(nil) }
                    .buttonStyle(InstrumentButtonStyle(emphasis: .secondary))
                Spacer(minLength: 0)
                Button("RESET") {
                    withAnimation(Theme.Motion.state) { settings.resetKeyBar() }
                }
                .buttonStyle(InstrumentButtonStyle(emphasis: .secondary))
                .disabled(settings.isDefaultKeyBar)
            }
            .padding(.horizontal, Theme.Metric.gutter)
            .padding(.vertical, Theme.Metric.grid * 3)
        }
        .background(Theme.panel)
    }
}

// MARK: - Catalog

/// Everything the bar can be given, grouped, each row stating the bytes it
/// sends. Tapping appends to the end of the row and comes straight back, since
/// where it lands is settable on the screen behind this one.
struct KeyBarCatalogView: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SettingScreen(title: "ADD KEY", annotation: "TAP TO APPEND TO THE ROW") {
            ForEach(KeyBarCatalog.groups) { group in
                HStack(spacing: Theme.Metric.grid * 2) {
                    MicroLabel(group.id, color: Theme.accent)
                    Rectangle().fill(Theme.rule).frame(height: 0.5)
                    if group.id == "AGENTS" {
                        Button("ADD ALL") {
                            settings.appendMissing(catalogIDs: KeyBarCatalog.agentSet)
                            dismiss()
                        }
                        .buttonStyle(InstrumentButtonStyle(emphasis: .secondary))
                        .accessibilityHint(Text("Adds escape, return, one, two, three, shift tab and control C, skipping any already in the row"))
                    }
                }
                .padding(.top, Theme.Metric.grid * 6)
                .padding(.bottom, Theme.Metric.grid * 2)

                VStack(spacing: 0) {
                    ForEach(Array(group.entries.enumerated()), id: \.element.id) { index, entry in
                        if index > 0 { Hairline() }
                        row(entry)
                    }
                }
            }
        }
    }

    private func row(_ entry: KeyBarCatalogEntry) -> some View {
        Button {
            settings.append(KeyBarKey(catalogID: entry.id))
            dismiss()
        } label: {
            HStack(spacing: Theme.Metric.grid * 3) {
                Text(entry.label)
                    .llFont(.micro)
                    .tracking(0.8)
                    .foregroundStyle(Theme.inkBright)
                    .lineLimit(1)
                    .frame(width: 40, height: 28)
                    .overlay { Rectangle().strokeBorder(Theme.rule, lineWidth: 0.5) }
                Text(entry.name)
                    .llValue()
                    .lineLimit(1)
                Spacer(minLength: Theme.Metric.grid * 2)
                MicroLabel(detail(entry))
                    .llMeasuredColumn()
                Text("+")
                    .llValueStrong(Theme.accent)
            }
            .frame(minHeight: Theme.Metric.hitTarget)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(InstrumentRowButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("add \(entry.name)"))
        .accessibilityValue(Text(detail(entry)))
    }

    /// What the key puts on the wire, in hex — the same readout the custom
    /// editor shows, so the two are read the same way. A tmux key prints its
    /// leader slot as `LDR`, because this screen is app-wide and the byte is
    /// per host.
    private func detail(_ entry: KeyBarCatalogEntry) -> String {
        switch entry.action {
        case .send(let template): return KeySequence.hex(template)
        case .latchCtrl, .latchAlt, .latchLeader: return "LATCHES"
        case .attachFile: return "SENDS A FILE"
        case .insertSnippet: return "TYPES A SNIPPET"
        case .paste: return "PASTES THE CLIPBOARD"
        case .find: return "SEARCHES THE OUTPUT"
        }
    }
}

// MARK: - One key

/// One slot in the row: how it looks, and, when it is a custom key, what it
/// sends.
///
/// Both kinds of key land here, which is the point. A catalog key used to be a
/// row that opened nothing, so `ESC` was `ESC` forever even though the cell is
/// the thing a thumb aims at and the name is the part the owner might disagree
/// with. Appearance is editable on every key; the sequence is editable only
/// where there is one to edit.
///
/// The rule this screen enforces for a custom key is why it validates as you
/// type: one that silently sends the wrong bytes is worse than no custom key at
/// all. So the resolved bytes are printed in hex under the field, and SAVE is
/// dead until the sequence parses.
struct KeyBarKeyView: View {
    /// nil adds a new custom key; an id edits that slot, catalog or custom.
    let editing: UUID?

    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var label = ""
    @State private var sequence = ""
    /// nil means this screen has not overridden the icon, so the key wears
    /// whatever the catalog gives it. See `KeyBarKey.icon`.
    @State private var icon: String?
    @FocusState private var focused: Field?

    private enum Field: Hashable { case label, sequence }

    /// The slot being edited, or nil while adding a new custom key.
    private var stored: KeyBarKey? { editing.flatMap { settings.key(id: $0) } }

    /// Whether this screen may edit what the key sends. A catalog key's bytes
    /// are the catalog's, and rewriting them here would leave a key called
    /// `ESC` sending something else.
    private var editsSequence: Bool { stored?.isCustom ?? true }

    private var title: String {
        guard let stored else { return "CUSTOM KEY" }
        return stored.isCustom ? "EDIT KEY" : "KEY"
    }

    var body: some View {
        SettingScreen(title: title, annotation: annotation) {
            specimen
            Hairline()
            FieldRow(label: "LABEL", annotation: labelAnnotation) {
                TextField("", text: $label, prompt: prompt(labelPrompt))
                    .focused($focused, equals: .label)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    // A cell is 44pt and sets at 10pt, so a long label is not
                    // small print, it is a truncated one. The limit is here
                    // rather than in the model because this is where someone
                    // finds out, while they are typing it.
                    .onChange(of: label) { _, typed in
                        let capped = String(typed.prefix(Self.labelLimit))
                        if capped != typed { label = capped }
                    }
            }
            Hairline()
            iconPicker
            Hairline()

            if editsSequence {
                FieldRow(label: "SENDS", annotation: "SEQUENCE", error: error) {
                    TextField("", text: $sequence, prompt: prompt("\\e[1;5D"))
                        .focused($focused, equals: .sequence)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .llFont(.value)
                }

                bytesPlate
                Hairline()
                syntax
            }

            HStack(spacing: Theme.Metric.grid * 3) {
                Button(editing == nil ? "ADD KEY" : "SAVE") { save() }
                    .buttonStyle(InstrumentButtonStyle(emphasis: .primary))
                    .disabled(!isSaveable)
                if editing != nil {
                    Button("REMOVE") {
                        if let editing { settings.remove(id: editing) }
                        dismiss()
                    }
                    .buttonStyle(InstrumentButtonStyle(emphasis: .destructive))
                }
                Spacer(minLength: 0)
            }
            .padding(.top, Theme.Metric.grid * 4)
        }
        .task {
            if let editing, let key = settings.key(id: editing) {
                label = key.label
                sequence = key.sequence
                icon = key.icon
            } else if let seed = Self.demoSequenceSeed ?? DemoSeed.customKeySeed {
                // Debug screenshot hook: a sequence in the field, so the hex
                // readout, the syntax table and the refusal can be looked at.
                label = seed.label
                sequence = seed.sequence
            }
        }
    }

    /// Four, not three: `BKSP`, `PGUP`, `CTRL` and `HOME` are what this app
    /// itself prints on a cell, and a limit that refuses to let anyone write
    /// what the catalog already ships would be arbitrary.
    static let labelLimit = 4

    /// The cell as the bar will draw it, at the size the bar draws it.
    ///
    /// The same device the font screen and the key bar screen both use: show
    /// the setting as the thing it produces. An icon picked from a grid and an
    /// icon on a 44pt cell are not the same sight, and the grid is not the one
    /// that matters.
    private var specimen: some View {
        HStack(spacing: Theme.Metric.grid * 4) {
            VStack(alignment: .leading, spacing: Theme.Metric.grid) {
                MicroLabel("AS THE TERMINAL WILL DRAW IT")
                MicroLabel(preview?.icon == nil ? "PRINTS ITS LABEL" : "WEARS AN ICON")
            }
            Spacer(minLength: 0)
            Group {
                if let preview {
                    KeyCellLabel(key: preview)
                } else {
                    Text("?")
                }
            }
            .llFont(.micro)
            .tracking(0.8)
            .foregroundStyle(preview == nil ? Theme.alertText : Theme.inkBright)
            .lineLimit(1)
            .frame(width: Theme.Metric.hitTarget, height: Theme.Metric.hitTarget)
            .overlay { Rectangle().strokeBorder(Theme.rule, lineWidth: 0.5) }
        }
        .padding(.vertical, Theme.Metric.grid * 3)
    }

    /// What the cell would look like if this screen were saved now.
    ///
    /// Built from the live fields rather than from the stored key, because a
    /// specimen that lags what has been typed is worse than none: it says the
    /// setting did not take.
    private var preview: ResolvedKey? {
        var candidate = stored ?? KeyBarKey(label: label, sequence: sequence)
        candidate.label = label
        candidate.icon = icon
        if candidate.isCustom { candidate.sequence = sequence }
        return candidate.resolved
    }

    private var labelAnnotation: String {
        if preview?.icon != nil { return "HIDDEN WHILE AN ICON IS SET" }
        return editsSequence ? "PRINTED ON THE CELL" : "OVERRIDES THE DEFAULT"
    }

    /// The icon the cell would wear right now, default included. What the grid
    /// marks as chosen, because the question a person is answering is "what
    /// does this key look like", not "which field did I edit".
    private var effectiveIcon: String? { preview?.icon }

    private var labelPrompt: String {
        guard let stored, !stored.isCustom,
              let entry = stored.catalogID.flatMap(KeyBarCatalog.entry(id:))
        else { return "^W" }
        return entry.label
    }

    /// The icon grid. Tapping the icon that is already set clears it, so there
    /// is a way back to the word without hunting for a reset button.
    private var iconPicker: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.grid * 3) {
            HStack(spacing: Theme.Metric.grid * 2) {
                MicroLabel("ICON")
                Spacer(minLength: 0)
                MicroLabel(effectiveIcon == nil ? "NONE" : "TAP AGAIN TO CLEAR")
            }
            ForEach(KeyBarIcon.groups) { group in
                VStack(alignment: .leading, spacing: Theme.Metric.grid * 2) {
                    MicroLabel(group.id)
                    // Fixed columns rather than adaptive: these are cells on a
                    // grid, and a grid that reflows by a few points per device
                    // stops reading as ruled paper.
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 6),
                        spacing: 0
                    ) {
                        ForEach(group.icons) { candidate in
                            iconCell(candidate)
                        }
                    }
                }
            }
        }
        .padding(.vertical, Theme.Metric.grid * 3)
    }

    private func iconCell(_ candidate: KeyBarIcon) -> some View {
        let selected = effectiveIcon == candidate.scalar
        return Button {
            // Clearing writes an empty string rather than nil, because nil
            // means "use the default" and the default is what is being cleared.
            icon = selected ? "" : candidate.scalar
        } label: {
            Text(candidate.scalar)
                .font(Font(TerminalFont.nerd(size: 17, bold: false)))
                .foregroundStyle(selected ? Theme.ground : Theme.ink)
                .frame(maxWidth: .infinity)
                .frame(height: Theme.Metric.hitTarget)
                .background(selected ? Theme.accent : Color.clear)
                .overlay { Rectangle().strokeBorder(Theme.rule, lineWidth: 0.5) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(candidate.name))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func prompt(_ text: String) -> Text {
        Text(text).foregroundColor(Theme.inkMuted)
    }

    /// Debug screenshot hook, the same idiom as `DemoSeed`: put any sequence in
    /// the field from the environment, so a readout like `LDR 63` can be looked
    /// at rather than reasoned about. Off unless the variable is set, and
    /// compiled out of release.
    private static var demoSequenceSeed: (label: String, sequence: String)? {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        guard let sequence = environment["LANDLINE_DEMO_SEQ"] else { return nil }
        return (environment["LANDLINE_DEMO_LABEL"] ?? "Lc", sequence)
        #else
        return nil
        #endif
    }

    private var parsed: Result<KeySequence.Template, KeySequence.ParseError> {
        KeySequence.parse(sequence)
    }

    /// The parsed sequence, still holding its leader slot. These settings are
    /// app-wide, so there is no host here to fill it in and the readout says so
    /// rather than printing a byte nobody chose.
    private var template: KeySequence.Template? {
        if case .success(let template) = parsed { return template }
        return nil
    }

    private var error: String? {
        // An empty field is not a mistake yet, it is a field nobody has filled
        // in. Only something typed can be wrong.
        guard !sequence.isEmpty, case .failure(let failure) = parsed else { return nil }
        return failure.message
    }

    private var annotation: String {
        // A catalog key's bytes are not editable here, so the annotation states
        // what it does rather than what is in a field this screen does not own.
        if !editsSequence {
            return stored.map { $0.settingsDetail } ?? "KEY"
        }
        guard let template, !template.isEmpty else { return "UNRESOLVED" }
        let count = template.byteCount
        return "\(count) \(count == 1 ? "BYTE" : "BYTES") / \(KeySequence.hex(template))"
    }

    /// The readout that makes a wrong sequence visible before it is saved.
    /// Drawn as a plate, the way the font screen draws its specimen: two
    /// registration marks, `ground`, and the value set large enough to read at
    /// arm's length.
    ///
    /// A `\L` prints as `LDR`, not as a byte. This screen has no host, so the
    /// only honest thing it can show for the leader is the slot itself, with one
    /// line under the plate saying who fills it in.
    private var bytesPlate: some View {
        VStack(alignment: .leading, spacing: Theme.Metric.grid * 2) {
            HStack(spacing: Theme.Metric.grid * 2) {
                MicroLabel("RESOLVED BYTES")
                Spacer(minLength: 0)
                MicroLabel(template.map { "\($0.byteCount)" } ?? "—").llMeasuredColumn()
            }
            Text(template.map { $0.isEmpty ? "—" : KeySequence.hex($0) } ?? "—")
                .llValueStrong(template == nil ? Theme.inkMuted : Theme.inkBright)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Theme.Metric.grid * 3)
                .padding(.horizontal, Theme.Metric.grid * 3)
                .background(Theme.ground)
                .overlay { RegistrationMarks(diagonal: .topLeadingBottomTrailing) }
                .accessibilityLabel(Text("resolved bytes"))
                .accessibilityValue(Text(template.map { KeySequence.hex($0) } ?? "does not parse"))
            if template?.needsLeader == true {
                proseText("LDR is filled in per host, from that host's tmux leader.")
                    .llProse()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Theme.Metric.grid * 3)
    }

    /// The whole syntax, printed. It is four lines; hiding it behind a link
    /// would mean typing an escape from memory, which is how a wrong byte gets
    /// saved.
    private var syntax: some View {
        VStack(alignment: .leading, spacing: 0) {
            MicroLabel("SYNTAX")
                .padding(.top, Theme.Metric.grid * 3)
                .padding(.bottom, Theme.Metric.grid * 2)
            ForEach(Array(KeySequence.syntaxRows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: Theme.Metric.grid * 3) {
                    Text(row.token)
                        .llValue(Theme.inkBright)
                        .frame(width: 92, alignment: .leading)
                        .llMeasuredColumn()
                    proseText(row.meaning)
                        .llProse()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, Theme.Metric.grid + 2)
            }
        }
    }

    /// A sequence that needs a leader is saveable here even though this screen
    /// cannot resolve it: the byte arrives with the host. What is refused is the
    /// same as before, a sequence that does not parse or produces nothing.
    private var isSaveable: Bool {
        // A catalog key is always saveable: everything on its screen is an
        // override, and clearing every field is a legitimate edit that puts the
        // key back the way the catalog ships it.
        guard editsSequence else { return true }
        guard let template, !template.isEmpty else { return false }
        // A custom key needs something on its cell. An icon counts: a key
        // wearing one never prints its label, so demanding a label as well
        // would be demanding text nobody will ever see.
        return effectiveIcon != nil || !label.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func save() {
        guard isSaveable else { return }
        let trimmedLabel = label.trimmingCharacters(in: .whitespaces)
        if let editing, var key = settings.key(id: editing) {
            key.label = trimmedLabel
            key.icon = icon
            if key.isCustom { key.sequence = sequence }
            settings.replace(key)
        } else {
            settings.append(KeyBarKey(label: trimmedLabel, sequence: sequence, icon: icon))
        }
        dismiss()
    }
}

// MARK: - Square glyph control

/// A 32pt square bordered cell holding one mono glyph: the ▲ ▼ × controls in
/// the key bar list. `InstrumentButtonStyle` is the same world but is sized for
/// a word, and three of them side by side would not leave room for the row.
struct SquareGlyphButtonStyle: ButtonStyle {
    var tint: Color = Theme.ink

    func makeBody(configuration: Configuration) -> some View {
        StatefulBody(configuration: configuration, tint: tint)
    }

    private struct StatefulBody: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .llFont(.value)
                .foregroundStyle(isEnabled ? tint : Theme.inkDim)
                .frame(width: 32, height: 32)
                .background(configuration.isPressed ? Theme.raised : Color.clear)
                .overlay {
                    Rectangle().strokeBorder(
                        isEnabled ? Theme.rule : Theme.rule.opacity(0.5),
                        lineWidth: 0.5
                    )
                }
                // The glyph is 32pt but the finger gets the row's full height,
                // so the 44pt floor is met without three fat squares crowding
                // the name column out of the row.
                .contentShape(Rectangle().inset(by: -6))
                .animation(Theme.Motion.state, value: configuration.isPressed)
        }
    }
}

/// Notifications when a machine needs you. Off until asked for, and turning it
/// on asks iOS first.
private struct AttentionNoticeToggle: View {
    @AppStorage(AttentionNotices.enabledKey) private var enabled = false
    @State private var refused = false

    var body: some View {
        InstrumentToggle(
            title: "NOTIFY WHEN A COMPUTER NEEDS YOU",
            isOn: Binding(get: { enabled }, set: { on in
                Task {
                    let allowed = await AttentionNotices.set(on)
                    refused = on && !allowed
                }
            }),
            note: refused
                ? "Notifications are off for Landline in iOS Settings."
                : "When a program rings the bell or asks for you. iOS decides when Landline may check, so a notice can come some minutes late.")
            .padding(.vertical, Theme.Metric.grid * 4)
    }
}

private struct OpenLastToggle: View {
    @AppStorage(QuickActions.openLastKey) private var openLast = false

    var body: some View {
        InstrumentToggle(
            title: "OPEN LAST COMPUTER AT LAUNCH",
            isOn: $openLast,
            note: "Launching Landline goes straight back to the computer you used last. Long-press the app icon for the others.")
            .padding(.vertical, Theme.Metric.grid * 4)
    }
}
