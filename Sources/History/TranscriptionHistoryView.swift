import AppKit
import SwiftUI

struct TranscriptionHistoryView: View {
    @ObservedObject var store: TranscriptionHistoryStore
    @ObservedObject var analytics: UsageAnalyticsStore
    @ObservedObject var session: TranscriptionHistorySession

    @State private var selection: UUID?
    @State private var searchText = ""
    @State private var draft = ""
    @State private var loadedText = ""
    @State private var showingOriginal = false
    @State private var copied = false
    @State private var confirmDelete = false
    @State private var confirmDeleteAll = false

    private var filteredEntries: [TranscriptionEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.entries }
        return store.entries.filter {
            $0.text.localizedCaseInsensitiveContains(query)
                || ($0.originalTranscription?.localizedCaseInsensitiveContains(query) ?? false)
                || ($0.sourceApplication?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var selectedEntry: TranscriptionEntry? {
        guard let selection else { return nil }
        return store.entries.first { $0.id == selection }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HSplitView {
                sidebar
                    .frame(minWidth: 270, idealWidth: 310, maxWidth: 370)
                detail
                    .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(
            minWidth: 800,
            maxWidth: .infinity,
            minHeight: 540,
            maxHeight: .infinity,
            alignment: .top
        )
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { selectInitialEntry() }
        .onChange(of: session.token) { _, _ in startFreshSession() }
        .onChange(of: selection) { _, _ in loadDraft() }
        .onChange(of: store.entries) { _, _ in repairSelection() }
        .alert("Delete this transcription?", isPresented: $confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { deleteSelected() }
        } message: {
            Text("This cannot be undone.")
        }
        .alert("Clear all transcription history?", isPresented: $confirmDeleteAll) {
            Button("Cancel", role: .cancel) {}
            Button("Clear History", role: .destructive) {
                store.deleteAll()
                analytics.recordInteraction(.historyDeleted)
                selection = nil
                draft = ""
            }
        } message: {
            Text("Every saved transcription will be permanently deleted from this Mac.")
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.indigo.opacity(0.85), .cyan.opacity(0.75)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "text.bubble.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)
            .shadow(color: .indigo.opacity(0.18), radius: 9, y: 4)

            VStack(alignment: .leading, spacing: 2) {
                Text("Transcription History")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text(historySummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Label("Stored locally", systemImage: "lock.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.quaternary, in: Capsule())
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 15)
        .background {
            LinearGradient(
                colors: [.indigo.opacity(0.08), .cyan.opacity(0.035), .clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.tertiary)
                TextField("Search transcriptions", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
            .padding(12)

            Divider()

            if store.entries.isEmpty {
                ContentUnavailableView(
                    "No Transcriptions Yet",
                    systemImage: "waveform.badge.mic",
                    description: Text("Your next successful dictation will appear here.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredEntries.isEmpty {
                ContentUnavailableView.search(text: searchText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredEntries, selection: $selection) { entry in
                    TranscriptionHistoryRow(entry: entry)
                        .tag(entry.id)
                        .contextMenu {
                            Button("Copy") { copy(entry.text) }
                            Button("Delete", role: .destructive) {
                                selection = entry.id
                                confirmDelete = true
                            }
                        }
                }
                .listStyle(.sidebar)
                // Rebuilding the list on every presentation drops the scroll
                // offset the previous session left behind.
                .id(session.token)
            }

            if store.hasUnreadableFiles {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Label("Some history could not be read. The file was kept.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                    Button("Show in Finder") { store.showUnreadableFilesInFinder() }
                        .buttonStyle(.link)
                }
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
            }

            Divider()
            HStack {
                Text("\(filteredEntries.count) shown")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Clear All…") { confirmDeleteAll = true }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(canClear ? Color.red : Color.secondary)
                    .disabled(!canClear)
            }
            .padding(.horizontal, 13)
            .frame(height: 38)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.42))
    }

    @ViewBuilder
    private var detail: some View {
        if let entry = selectedEntry {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.createdAt.formatted(date: .long, time: .shortened))
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                        HStack(spacing: 10) {
                            if let app = entry.sourceApplication {
                                Label(app, systemImage: "app.fill")
                            }
                            if let duration = entry.recordingDuration {
                                Label(Self.durationFormatter.string(from: duration) ?? "", systemImage: "timer")
                            }
                            if !entry.languages.isEmpty {
                                Label(
                                    entry.languages.joined(separator: " · ").uppercased(),
                                    systemImage: "character.bubble")
                            }
                            if entry.updatedAt != nil {
                                Label("Edited", systemImage: "pencil")
                            }
                            if entry.inputMode == .promptInput {
                                Label("Prompt input", systemImage: "sparkles")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                if entry.inputMode == .promptInput {
                    Text(
                        entry.polishingFailed == true
                            ? "Prompt polishing unavailable — original transcription used."
                            : entry.polishingFailed == nil
                                ? "Original saved; polishing has not completed."
                                : "Prompt polished, preserving your intent."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                TextEditor(text: $draft)
                    .font(.system(size: 15, design: .rounded))
                    .lineSpacing(4)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 13))
                    .overlay {
                        RoundedRectangle(cornerRadius: 13)
                            .strokeBorder(.primary.opacity(0.08))
                    }

                if let original = entry.originalTranscription {
                    DisclosureGroup("Original transcription", isExpanded: $showingOriginal) {
                        VStack(alignment: .leading, spacing: 8) {
                            ScrollView {
                                Text(original)
                                    .font(.system(size: 13))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxHeight: 120)
                            Button("Copy original") { copy(original) }
                                .controlSize(.small)
                        }
                        .padding(.top, 8)
                    }
                    .font(.caption)
                }

                HStack(spacing: 9) {
                    Button {
                        copy(draft)
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Save Changes") { saveDraft() }
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(!hasUnsavedChanges)

                    Spacer()
                    Button("Delete…", role: .destructive) { confirmDelete = true }
                }
            }
            .padding(20)
        } else {
            ContentUnavailableView(
                "Select a Transcription",
                systemImage: "text.bubble",
                description: Text("Review, edit, and copy your dictated text.")
            )
        }
    }

    private var historySummary: String {
        let count = store.entries.count
        return count == 1 ? "1 saved transcription" : "\(count) saved transcriptions"
    }

    private var canClear: Bool { !store.entries.isEmpty || store.hasUnreadableFiles }

    private var hasUnsavedChanges: Bool {
        guard let entry = selectedEntry else { return false }
        let cleanDraft = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !cleanDraft.isEmpty && cleanDraft != entry.text
    }

    private func selectInitialEntry() {
        guard selection == nil else { return }
        selection = filteredEntries.first?.id
        loadDraft()
    }

    /// Opens the window in its default state instead of resuming wherever the
    /// last session was left: no search filter, newest entry selected, list
    /// scrolled back to the top.
    private func startFreshSession() {
        searchText = ""
        selection = store.entries.first?.id
        loadDraft()
    }

    private func repairSelection() {
        if let selection, store.entries.contains(where: { $0.id == selection }) {
            let updatedText = selectedEntry?.text ?? ""
            draft = Self.refreshedDraft(draft, previouslyLoaded: loadedText, updatedText: updatedText)
            loadedText = updatedText
        } else {
            selection = filteredEntries.first?.id
            loadDraft()
        }
    }

    private func loadDraft() {
        draft = selectedEntry?.text ?? ""
        loadedText = draft
        showingOriginal = false
        copied = false
    }

    nonisolated static func refreshedDraft(_ draft: String, previouslyLoaded: String, updatedText: String) -> String {
        draft == previouslyLoaded ? updatedText : draft
    }

    private func saveDraft() {
        guard let selection else { return }
        store.update(id: selection, text: draft)
        analytics.recordInteraction(.historyEdited)
        loadDraft()
    }

    private func deleteSelected() {
        guard let selection else { return }
        let currentIndex = store.entries.firstIndex { $0.id == selection } ?? 0
        store.delete(id: selection)
        analytics.recordInteraction(.historyDeleted)
        let nextIndex = min(currentIndex, max(store.entries.count - 1, 0))
        self.selection = store.entries.isEmpty ? nil : store.entries[nextIndex].id
        loadDraft()
    }

    private func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        analytics.recordInteraction(.historyCopied)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            copied = false
        }
    }

    private static let durationFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.minute, .second]
        formatter.unitsStyle = .abbreviated
        formatter.zeroFormattingBehavior = .pad
        return formatter
    }()
}

private struct TranscriptionHistoryRow: View {
    let entry: TranscriptionEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.text)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 5) {
                if entry.inputMode == .promptInput {
                    Label("Prompt input", systemImage: "sparkles")
                }
                Text(entry.createdAt.formatted(.relative(presentation: .named)))
                if let app = entry.sourceApplication {
                    Text("·")
                    Text(app).lineLimit(1)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }
}
