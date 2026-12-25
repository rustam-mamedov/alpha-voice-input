import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum UsageInsightsRange: String, CaseIterable, Identifiable {
    case sevenDays
    case thirtyDays
    case allTime

    var id: String { rawValue }
    var title: String {
        switch self {
        case .sevenDays: return "7 days"
        case .thirtyDays: return "30 days"
        case .allTime: return "All time"
        }
    }
    var cutoff: Date? {
        switch self {
        case .sevenDays: return Calendar.current.date(byAdding: .day, value: -7, to: Date())
        case .thirtyDays: return Calendar.current.date(byAdding: .day, value: -30, to: Date())
        case .allTime: return nil
        }
    }
}

struct UsageInsightsView: View {
    @ObservedObject var store: UsageAnalyticsStore
    @ObservedObject var settings: AppSettings

    @State private var range: UsageInsightsRange = .thirtyDays
    @State private var reportCopied = false
    @State private var exportStatus = ""
    @State private var confirmClear = false

    private var sessions: [UsageSessionRecord] {
        guard let cutoff = range.cutoff else { return store.sessions }
        return store.sessions.filter { $0.startedAt >= cutoff }
    }

    private var interactions: [UsageInteractionEvent] {
        guard let cutoff = range.cutoff else { return store.interactions }
        return store.interactions.filter { $0.occurredAt >= cutoff }
    }

    private var snapshot: UsageInsightsSnapshot {
        UsageInsightsSnapshot(sessions: sessions, interactions: interactions)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                        .id("usage-insights-top")

                    if sessions.isEmpty {
                        emptyState
                    } else {
                        metricGrid
                        diagnostics
                        observations
                    }

                    privacyAndControls
                }
                .padding(24)
            }
            .onAppear {
                // macOS may focus the first button at the bottom of a newly
                // created window and scroll it into view. Put the dashboard at
                // its natural starting point after focus resolution completes.
                DispatchQueue.main.async {
                    proxy.scrollTo("usage-insights-top", anchor: .top)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 840, minHeight: 620)
        .alert("Clear all usage analytics?", isPresented: $confirmClear) {
            Button("Cancel", role: .cancel) {}
            Button("Clear Analytics", role: .destructive) { store.deleteAll() }
        } message: {
            Text(
                "Transcription history is not affected. Only privacy-safe metrics and interaction events will be removed."
            )
        }
        .onChange(of: settings.usageAnalyticsEnabled) { _, enabled in
            if enabled { store.recordInteraction(.insightsOpened) }
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.cyan.opacity(0.92), .indigo.opacity(0.90)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 25, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 58, height: 58)
            .shadow(color: .indigo.opacity(0.24), radius: 13, y: 6)

            VStack(alignment: .leading, spacing: 4) {
                Text("Usage Insights")
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                Text("How you use voice input, measured on this Mac.")
                    .font(.system(size: 13.5, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Range", selection: $range) {
                ForEach(UsageInsightsRange.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 250)
            Label("Local only", systemImage: "lock.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.quaternary, in: Capsule())
        }
        .padding(20)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [.indigo.opacity(0.16), .cyan.opacity(0.07), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.cyan.opacity(0.16))
        }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "Your baseline starts here",
            systemImage: "waveform.path.ecg.rectangle",
            description: Text(
                settings.usageAnalyticsEnabled
                    ? "Use dictation normally. Privacy-safe metrics will appear after your next session."
                    : "Turn on local usage analytics below to see metrics here.")
        )
        .frame(maxWidth: .infinity, minHeight: 260)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 18))
    }

    private var metricGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            UsageMetricCard(
                title: "Successful",
                value: "\(snapshot.successfulDictations)",
                detail: "dictations",
                systemImage: "checkmark.circle.fill",
                color: .green
            )
            UsageMetricCard(
                title: "Active days",
                value: "\(snapshot.activeDays)",
                detail: "with voice input",
                systemImage: "calendar.badge.checkmark",
                color: .cyan
            )
            UsageMetricCard(
                title: "Success rate",
                value: snapshot.successRate?.formatted(.percent.precision(.fractionLength(0))) ?? "—",
                detail: snapshot.successRate == nil ? "collecting baseline" : "tracked attempts",
                systemImage: "scope",
                color: .indigo
            )
            UsageMetricCard(
                title: "Time saved",
                value: formatMinutes(snapshot.estimatedTypingMinutesSaved),
                detail: "typing estimate",
                systemImage: "clock.badge.checkmark.fill",
                color: .orange
            )
        }
    }

    private var diagnostics: some View {
        HStack(alignment: .top, spacing: 14) {
            insightCard(title: "WORKFLOW", systemImage: "waveform.path") {
                metricLine(
                    "Words dictated",
                    value: snapshot.totalWords.formatted(),
                    icon: "text.word.spacing"
                )
                Divider()
                metricLine(
                    "Median recording",
                    value: formatDuration(snapshot.medianRecordingDuration),
                    icon: "mic.fill"
                )
                Divider()
                metricLine(
                    "Median wait outside recording",
                    value: formatDuration(snapshot.medianProcessingTime),
                    icon: "bolt.fill"
                )
                Divider()
                metricLine(
                    "Hands-free share",
                    value: snapshot.handsFreeShare?.formatted(.percent.precision(.fractionLength(0))) ?? "Collecting",
                    icon: "hands.sparkles.fill"
                )
            }

            insightCard(title: "TOP DESTINATIONS", systemImage: "app.connected.to.app.below.fill") {
                if snapshot.topApplications.isEmpty {
                    collectingRow
                } else {
                    let maximum = Double(snapshot.topApplications.first?.count ?? 1)
                    ForEach(Array(snapshot.topApplications.enumerated()), id: \.element.name) { index, app in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(app.name).lineLimit(1)
                                Spacer()
                                Text("\(app.count)").foregroundStyle(.secondary)
                            }
                            .font(.caption.weight(.medium))
                            ProgressView(value: Double(app.count), total: maximum)
                                .tint(index == 0 ? .cyan : .indigo.opacity(0.72))
                        }
                        if index < snapshot.topApplications.count - 1 { Divider() }
                    }
                }
            }

            insightCard(title: "SESSION OUTCOMES", systemImage: "chart.bar.fill") {
                if snapshot.outcomeCounts.isEmpty {
                    collectingRow
                } else {
                    ForEach(snapshot.outcomeCounts, id: \.outcome.rawValue) { item in
                        HStack(spacing: 9) {
                            Circle()
                                .fill(outcomeColor(item.outcome))
                                .frame(width: 8, height: 8)
                            Text(item.outcome.title)
                            Spacer()
                            Text("\(item.count)")
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption.weight(.medium))
                    }
                }
                if store.sessions.contains(where: \.isBackfilled) {
                    Divider()
                    Text("Success rate excludes historical backfill.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var observations: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label("OBSERVATIONS", systemImage: "sparkles")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)

            ForEach(snapshot.observations) { observation in
                HStack(alignment: .top, spacing: 13) {
                    Image(systemName: observation.systemImage)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.cyan)
                        .frame(width: 32, height: 32)
                        .background(.cyan.opacity(0.10), in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(observation.title)
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        Text(observation.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                .padding(13)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 13))
            }
        }
        .padding(17)
        .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.07)) }
    }

    private var privacyAndControls: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(.green)
                    .frame(width: 28, height: 28)
                    .background(.green.opacity(0.10), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Toggle("Local usage analytics", isOn: $settings.usageAnalyticsEnabled)
                        .font(.headline)
                    Text(
                        "Never stores dictated text, audio, API keys, clipboard contents, or file names. Nothing is uploaded automatically."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider()

            HStack(spacing: 9) {
                Button {
                    copyReport()
                } label: {
                    Label(
                        reportCopied ? "Report copied" : "Copy report",
                        systemImage: reportCopied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
                .disabled(sessions.isEmpty)

                Button("Export JSON…") { exportJSON() }
                    .disabled(sessions.isEmpty && interactions.isEmpty)
                Button("Reveal data file") {
                    NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
                }
                .disabled(!FileManager.default.fileExists(atPath: store.fileURL.path))
                Spacer()
                if !exportStatus.isEmpty {
                    Text(exportStatus).font(.caption).foregroundStyle(.secondary)
                }
                Button("Clear…", role: .destructive) { confirmClear = true }
                    .disabled(store.sessions.isEmpty && store.interactions.isEmpty)
            }
        }
        .padding(17)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.07)) }
    }

    private func insightCard<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
            content()
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 185, alignment: .topLeading)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 17))
        .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(.primary.opacity(0.07)) }
    }

    private func metricLine(_ title: String, value: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 16)
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
        .font(.caption.weight(.medium))
    }

    private var collectingRow: some View {
        Label("Collecting baseline", systemImage: "hourglass")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 90, alignment: .center)
    }

    private func copyReport() {
        let report = snapshot.markdownReport()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        store.recordInteraction(.insightsReportCopied)
        reportCopied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            reportCopied = false
        }
    }

    private func exportJSON() {
        let panel = NSSavePanel()
        panel.title = "Export privacy-safe usage analytics"
        panel.nameFieldStringValue = "Alpha-Voice-Input-Usage-\(Self.exportDate.string(from: Date())).json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.exportData(sessions: sessions, interactions: interactions).write(to: url, options: [.atomic])
            store.recordInteraction(.analyticsExported)
            exportStatus = "Exported"
        } catch {
            exportStatus = "Export failed"
        }
    }

    private func formatDuration(_ value: TimeInterval?) -> String {
        guard let value else { return "Collecting" }
        if value < 60 { return "\(value.formatted(.number.precision(.fractionLength(1))))s" }
        return UsageInsightsView.durationFormatter.string(from: value) ?? "—"
    }

    private func formatMinutes(_ value: Double) -> String {
        if value < 1 { return "<1 min" }
        if value < 60 { return "\(value.formatted(.number.precision(.fractionLength(0)))) min" }
        return "\((value / 60).formatted(.number.precision(.fractionLength(1))))h"
    }

    private func outcomeColor(_ outcome: UsageOutcome) -> Color {
        switch outcome {
        case .success: return .green
        case .cancelled, .noSpeech: return .secondary
        case .setupRequired: return .orange
        case .recordingFailed, .transcriptionFailed, .insertionFailed: return .red
        }
    }

    private static let durationFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    private static let exportDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

private struct UsageMetricCard: View {
    let title: String
    let value: String
    let detail: String
    let systemImage: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: systemImage).foregroundStyle(color)
            }
            Text(value)
                .font(.system(size: 25, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(color.opacity(0.13)) }
    }
}
