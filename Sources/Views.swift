import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject private var model: RecorderModel

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.micDenied { micDeniedBanner }
            Divider()
            recorder
            Divider()
            takesList
            Divider()
            footer
        }
        .navigationTitle(model.folder?.lastPathComponent ?? "VO Recorder")
        .alert(
            "Something went wrong",
            isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var header: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                RowIcon(systemName: "folder")
                HStack(spacing: 8) {
                    if let folder = model.folder {
                        Text(verbatim: folder.path)
                            .lineLimit(1)
                            .truncationMode(.head)
                            .help(folder.path)
                            .foregroundStyle(model.folderAvailable ? .primary : .secondary)
                        if !model.folderAvailable {
                            Text("unavailable").font(.caption).foregroundStyle(.red)
                        }
                    } else {
                        Text("No folder selected").foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("Choose Folder…") { model.chooseFolder() }
                        .disabled(model.isRecording)
                    Button { model.openFolder() } label: { Image(systemName: "arrow.up.forward.app") }
                        .help("Open folder in Finder")
                        .accessibilityLabel("Open folder in Finder")
                        .disabled(model.folder == nil)
                }
            }
            GridRow {
                RowIcon(systemName: "mic")
                Picker("Microphone", selection: Binding(get: { model.deviceID }, set: { model.selectDevice($0) })) {
                    if model.devices.isEmpty { Text("No microphones").tag("") }
                    ForEach(model.devices, id: \.uniqueID) { device in
                        Text(verbatim: device.localizedName).tag(device.uniqueID)
                    }
                }
                .labelsHidden()
                .fixedSize()
                .disabled(model.isRecording)
            }
        }
        .padding(16)
    }

    private var micDeniedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text("No microphone access. Allow it for VO Recorder in System Settings.")
            Spacer()
            Button("Open Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.yellow.opacity(0.12))
    }

    private var statusTitle: LocalizedStringKey {
        if model.isSaving { return "Saving…" }
        return model.folder == nil ? "Choose a folder" : "Ready to record"
    }

    private var recorder: some View {
        HStack(alignment: .center, spacing: 20) {
            RecordButton(isRecording: model.isRecording, isEnabled: model.folderAvailable && !model.micDenied && !model.isSaving) {
                model.toggleRecording()
            }
            VStack(alignment: .leading, spacing: 8) {
                if model.isRecording, let start = model.recordingStarted {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        TimelineView(.periodic(from: .now, by: 0.1)) { context in
                            Text(verbatim: formatTime(context.date.timeIntervalSince(start), tenths: true))
                        }
                        .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.red)
                        Text(verbatim: model.recordingName).foregroundStyle(.secondary)
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(statusTitle).font(.system(size: 20, weight: .semibold))
                        if model.folderAvailable && !model.isSaving {
                            Text("next file: \(model.nextTakeName)").foregroundStyle(.secondary)
                        }
                    }
                }
                LevelMeter(level: model.level, peak: model.peak)
                if model.peak > -1 {
                    Text("Clipping: lower the gain on the receiver").font(.caption).foregroundStyle(.red)
                } else {
                    Text("Keep peaks around −12…−6 dB").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
    }

    @ViewBuilder
    private var takesList: some View {
        if model.folder == nil {
            ContentUnavailableView {
                Label("No folder selected", systemImage: "folder.badge.plus")
            } description: {
                Text("Choose the folder where your takes will be saved.")
            } actions: {
                Button("Choose Folder…") { model.chooseFolder() }
            }
            .frame(maxHeight: .infinity)
        } else if model.takes.isEmpty {
            ContentUnavailableView(
                "No takes yet",
                systemImage: "waveform",
                description: Text("Press R or the red button to record your first take.")
            )
            .frame(maxHeight: .infinity)
        } else {
            List(selection: $model.selection) {
                ForEach(model.takes) { take in
                    TakeRow(take: take)
                }
            }
            .listStyle(.inset)
            .contextMenu(forSelectionType: String.self) { ids in
                if let id = ids.first {
                    Button(model.playingID == id ? "Stop" : "Play" as LocalizedStringKey) { model.togglePlay(id) }
                    Button("Show in Finder") { model.reveal(id) }
                    Divider()
                    Button("Move to Trash", role: .destructive) { model.moveToTrash(id) }
                }
            } primaryAction: { ids in
                if let id = ids.first { model.togglePlay(id) }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            ShortcutHint(key: "R", label: "record / stop")
            ShortcutHint(key: "Space", label: "play")
            ShortcutHint(key: "⌘⌫", label: "to Trash")
            Spacer()
            Text("Takes: \(model.takes.count)").foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

struct RowIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .foregroundStyle(.secondary)
            .frame(width: 20, alignment: .center)
            .gridColumnAlignment(.center)
    }
}

struct TakeRow: View {
    @EnvironmentObject private var model: RecorderModel
    let take: Take

    private var isPlaying: Bool { model.playingID == take.id }

    var body: some View {
        HStack(spacing: 12) {
            Button { model.togglePlay(take.id) } label: {
                Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .help(isPlaying ? "Stop" : "Play")
            .accessibilityLabel(isPlaying ? Text("Stop \(take.name)") : Text("Play \(take.name)"))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    Text(verbatim: take.name).fontWeight(isPlaying ? .semibold : .regular)
                    Spacer()
                    Text(verbatim: formatTime(take.duration)).monospacedDigit().foregroundStyle(.secondary)
                    Text(take.created, format: .dateTime.day().month(.abbreviated).hour().minute())
                        .foregroundStyle(.secondary)
                }
                if isPlaying {
                    HStack(spacing: 8) {
                        Slider(
                            value: Binding(get: { model.playPosition }, set: { model.seek(to: $0) }),
                            in: 0...max(model.playDuration, 0.01)
                        )
                        .controlSize(.small)
                        Text(verbatim: formatTime(model.playPosition))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Button { model.moveToTrash(take.id) } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Move to Trash")
            .accessibilityLabel(Text("Delete \(take.name)"))
        }
        .padding(.vertical, 4)
    }
}

struct RecordButton: View {
    let isRecording: Bool
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color.red.gradient)
                    .frame(width: 64, height: 64)
                    .shadow(color: .red.opacity(isRecording ? 0.55 : 0.2), radius: isRecording ? 10 : 3)
                if isRecording {
                    RoundedRectangle(cornerRadius: 5).fill(.white).frame(width: 22, height: 22)
                } else {
                    Circle().strokeBorder(.white.opacity(0.9), lineWidth: 3).frame(width: 50, height: 50)
                }
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .help(isRecording ? "Stop recording (R)" : "Record (R)")
        .accessibilityLabel(isRecording ? "Stop recording" : "Record")
    }
}

struct LevelMeter: View {
    let level: Float
    let peak: Float

    private func fraction(_ db: Float) -> CGFloat {
        CGFloat(max(0, min(1, (db + 60) / 60)))
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.08))
                LinearGradient(
                    stops: [
                        .init(color: .green, location: 0),
                        .init(color: .green, location: 0.8),
                        .init(color: .yellow, location: 0.8),
                        .init(color: .yellow, location: 0.95),
                        .init(color: .red, location: 0.95),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .mask(alignment: .leading) {
                    Rectangle().frame(width: width * fraction(level))
                }
                .clipShape(RoundedRectangle(cornerRadius: 3))
                ForEach([-12, -6] as [Float], id: \.self) { mark in
                    Rectangle().fill(Color.primary.opacity(0.25)).frame(width: 1).offset(x: width * fraction(mark))
                }
                if peak > -60 {
                    Rectangle()
                        .fill(peak > -1 ? Color.red : Color.primary.opacity(0.7))
                        .frame(width: 2)
                        .offset(x: max(0, width * fraction(peak) - 2))
                }
            }
        }
        .frame(height: 10)
        .accessibilityLabel("Input level")
        .accessibilityValue(peak > -60 ? Text("\(Int(peak.rounded())) dB") : Text("silence"))
    }
}

struct ShortcutHint: View {
    let key: LocalizedStringKey
    let label: LocalizedStringKey

    var body: some View {
        HStack(spacing: 5) {
            Text(key)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
            Text(label).foregroundStyle(.secondary)
        }
    }
}

func formatTime(_ seconds: TimeInterval, tenths: Bool = false) -> String {
    let total = max(0, seconds)
    let minutes = Int(total) / 60
    let secs = Int(total) % 60
    if tenths {
        return String(format: "%02d:%02d.%d", minutes, secs, Int(total * 10) % 10)
    }
    return String(format: "%d:%02d", minutes, secs)
}
