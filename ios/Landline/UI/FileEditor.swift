import SwiftUI
import UIKit

/// The file `landlined edit` handed over, as plain text. Nothing is kept on the
/// phone: the text lives in this view, and closing it either saves to the host
/// or drops it.
struct FileEditorView: View {
    let edit: HostEdit
    let load: () async throws -> String
    let save: (String) async throws -> Void
    let cancel: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var buffer: EditBuffer?
    @State private var text = ""
    @State private var failure: String?
    @State private var saving = false
    @State private var confirmingDiscard = false

    private var changed: Bool { buffer.map { text != $0.editable } ?? false }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let failure {
                Text(failure)
                    .llProse(Theme.warn)
                    .padding(Theme.Metric.gutter)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Hairline()
            }
            if buffer != nil {
                PlainTextEditor(text: $text)
                    .accessibilityLabel(Text("contents of \(edit.name)"))
            } else if failure == nil {
                MicroLabel("LOADING")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
            }
        }
        .background(Theme.ground)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
        .task { await open() }
        .confirmationDialog("Discard your changes to \(edit.name)?", isPresented: $confirmingDiscard,
                            titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { close() }
            Button("Keep editing", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            HeaderLeadingCell(kind: .close) {
                if changed { confirmingDiscard = true } else { close() }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(edit.name)
                    .llTitle()
                    .lineLimit(1)
                    .truncationMode(.middle)
                MicroLabel(changed ? "EDITED / NOT SAVED" : "FROM HOST / \(edit.bytes) BYTES")
                    .padding(.top, Theme.Metric.grid * 2)
                    .llMeasuredColumn()
            }
            .padding(.horizontal, Theme.Metric.gutter)
            .padding(.vertical, Theme.Metric.grid * 3)
            Spacer(minLength: 0)
            Button(saving ? "..." : "SAVE") { Task { await commit() } }
                .buttonStyle(InstrumentButtonStyle(emphasis: .primary))
                .disabled(buffer == nil || saving)
                .padding(.trailing, Theme.Metric.gutter)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.panel)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func open() async {
        guard buffer == nil else { return }
        do {
            let loaded = EditBuffer(try await load())
            buffer = loaded
            text = loaded.editable
        } catch {
            failure = "Could not load the file: \((error as? UploadError)?.message ?? error.localizedDescription). It may have been cancelled on the computer."
        }
    }

    private func commit() async {
        guard let buffer else { return }
        saving = true
        defer { saving = false }
        do {
            try await save(buffer.saved(text))
            dismiss()
        } catch {
            failure = "Not saved: \((error as? UploadError)?.message ?? error.localizedDescription). Your text is still here."
        }
    }

    private func close() {
        Task { await cancel() }
        dismiss()
    }
}

/// A text view that leaves the text alone: no smart quotes or dashes, no
/// autocorrect or capitals, and a TAB key, because a config file is not prose.
struct PlainTextEditor: UIViewRepresentable {
    @Binding var text: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.text = text
        view.font = UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        view.textColor = UIColor(Theme.inkBright)
        view.backgroundColor = UIColor(Theme.ground)
        view.tintColor = UIColor(Theme.ok)
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.spellCheckingType = .no
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.inlinePredictionType = .no
        view.keyboardAppearance = .dark
        view.alwaysBounceVertical = true
        view.keyboardDismissMode = .interactive
        view.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        view.accessibilityIdentifier = "file-editor"
        let bar = UIToolbar()
        bar.barStyle = .black
        bar.items = [
            UIBarButtonItem(title: "TAB", style: .plain, target: context.coordinator,
                            action: #selector(Coordinator.insertTab)),
            UIBarButtonItem(systemItem: .flexibleSpace),
            UIBarButtonItem(title: "HIDE KEYBOARD", style: .plain, target: view,
                            action: #selector(UIResponder.resignFirstResponder)),
        ]
        bar.items?.first?.accessibilityLabel = "tab"
        bar.sizeToFit()
        view.inputAccessoryView = bar
        context.coordinator.view = view
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if view.text != text { view.text = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>
        weak var view: UITextView?
        init(text: Binding<String>) { self.text = text }

        func textViewDidChange(_ textView: UITextView) { text.wrappedValue = textView.text }

        @objc func insertTab() {
            view?.insertText("\t")
        }
    }
}
