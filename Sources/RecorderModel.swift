@preconcurrency import AVFoundation
@preconcurrency import AppKit
import Combine

struct Take: Identifiable {
    let url: URL
    let duration: TimeInterval
    let created: Date
    var id: String { url.path }
    var name: String { url.lastPathComponent }
}

@MainActor
final class RecorderModel: NSObject, ObservableObject {
    @Published private(set) var folder: URL?
    @Published private(set) var takes: [Take] = []
    @Published var selection: String?
    @Published private(set) var devices: [AVCaptureDevice] = []
    @Published private(set) var deviceID = ""
    @Published private(set) var isRecording = false
    @Published private(set) var isSaving = false
    @Published private(set) var recordingStarted: Date?
    @Published private(set) var recordingName = ""
    @Published private(set) var level: Float = -160
    @Published private(set) var peak: Float = -160
    @Published private(set) var playingID: String?
    @Published private(set) var playPosition: TimeInterval = 0
    @Published private(set) var playDuration: TimeInterval = 0
    @Published private(set) var micDenied = false
    @Published var errorMessage: String?

    private enum Keys {
        static let folder = "folderPath"
        static let device = "deviceID"
    }

    private static let audioExtensions: Set<String> = ["wav", "m4a", "mp3", "aif", "aiff", "caf", "flac"]

    private let session = AVCaptureSession()
    private let fileOutput = AVCaptureAudioFileOutput()
    private var input: AVCaptureDeviceInput?
    private var player: AVAudioPlayer?
    private var meterTimer: Timer?
    private var playTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var keyMonitor: Any?
    private let defaults = UserDefaults.standard

    override init() {
        super.init()
        if let path = defaults.string(forKey: Keys.folder) {
            folder = URL(fileURLWithPath: path, isDirectory: true)
        }
        reloadTakes()
        observeNotifications()
        installKeyMonitor()
        requestMicrophoneAccess()
    }

    var nextTakeName: String {
        guard let folder else { return "take_001.wav" }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let numbers = names.compactMap { name -> Int? in
            guard name.lowercased().hasPrefix("take_") else { return nil }
            return Int(name.dropFirst(5).prefix { $0.isNumber })
        }
        return String(format: "take_%03d.wav", (numbers.max() ?? 0) + 1)
    }

    var folderAvailable: Bool {
        guard let folder else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    // MARK: Folder

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Choose")
        panel.message = String(localized: "Folder where takes are saved")
        if let folder { panel.directoryURL = folder }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        stopPlayback()
        folder = url
        defaults.set(url.path, forKey: Keys.folder)
        selection = nil
        reloadTakes()
    }

    func openFolder() {
        guard let folder else { return }
        NSWorkspace.shared.open(folder)
    }

    func reveal(_ id: String) {
        guard let take = takes.first(where: { $0.id == id }) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([take.url])
    }

    func reloadTakes() {
        guard let folder, folderAvailable else {
            takes = []
            return
        }
        let recordingPath = isRecording || isSaving ? folder.appendingPathComponent(recordingName).path : nil
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        takes = urls
            .filter { Self.audioExtensions.contains($0.pathExtension.lowercased()) && $0.path != recordingPath }
            .map { url in
                let created = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                let duration = (try? AVAudioFile(forReading: url)).map { Double($0.length) / $0.fileFormat.sampleRate } ?? 0
                return Take(url: url, duration: duration, created: created)
            }
            .sorted { $0.created > $1.created }
        if let selection, !takes.contains(where: { $0.id == selection }) {
            self.selection = nil
        }
    }

    // MARK: Microphone

    func selectDevice(_ id: String) {
        defaults.set(id, forKey: Keys.device)
        configureInput(devices.first { $0.uniqueID == id })
    }

    private func requestMicrophoneAccess() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                Task { @MainActor in
                    if granted { self.startSession() } else { self.micDenied = true }
                }
            }
        default:
            micDenied = true
        }
    }

    private func startSession() {
        micDenied = false
        session.beginConfiguration()
        if session.canAddOutput(fileOutput) { session.addOutput(fileOutput) }
        session.commitConfiguration()
        refreshDevices()
        let session = self.session
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
        meterTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateMeter() }
        }
    }

    private func refreshDevices() {
        devices = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        ).devices
        let preferred = defaults.string(forKey: Keys.device)
        let target = devices.first { $0.uniqueID == preferred }
            ?? devices.first { $0.localizedName.localizedCaseInsensitiveContains("Wireless Microphone") || $0.manufacturer.localizedCaseInsensitiveContains("DJI") }
            ?? AVCaptureDevice.default(for: .audio)
        let connected = input.map { current in devices.contains { $0.uniqueID == current.device.uniqueID } } ?? false
        if target?.uniqueID != input?.device.uniqueID || !connected {
            configureInput(target)
        }
    }

    private func configureInput(_ device: AVCaptureDevice?) {
        guard !isRecording else { return }
        session.beginConfiguration()
        if let input { session.removeInput(input) }
        input = nil
        if let device, let newInput = try? AVCaptureDeviceInput(device: device), session.canAddInput(newInput) {
            session.addInput(newInput)
            input = newInput
        }
        session.commitConfiguration()
        deviceID = input?.device.uniqueID ?? ""
    }

    private func updateMeter() {
        let channels = fileOutput.connections.first?.audioChannels ?? []
        let finite = { (value: Float) in value.isFinite ? max(value, -160) : -160 }
        level = channels.map { finite($0.averagePowerLevel) }.max() ?? -160
        peak = channels.map { finite($0.peakHoldLevel) }.max() ?? -160
    }

    // MARK: Recording

    func toggleRecording() {
        isRecording ? stopRecording() : startRecording()
    }

    func startRecording() {
        guard !isSaving else { return }
        guard let folder, folderAvailable else {
            errorMessage = folder == nil
                ? String(localized: "Choose a folder first.")
                : String(localized: "Folder is unavailable: \(folder!.path)")
            return
        }
        guard input != nil else {
            errorMessage = String(localized: "Microphone not found. Connect the receiver and pick it in the list.")
            return
        }
        stopPlayback()
        recordingName = nextTakeName
        fileOutput.startRecording(
            to: folder.appendingPathComponent(recordingName),
            outputFileType: .wav,
            recordingDelegate: self
        )
        isRecording = true
        recordingStarted = Date()
    }

    func stopRecording() {
        guard isRecording else { return }
        fileOutput.stopRecording()
    }

    private func recordingFinished(url: URL, failure: String?) {
        isRecording = false
        isSaving = true
        recordingStarted = nil
        if let failure { errorMessage = String(localized: "Recording stopped unexpectedly: \(failure)") }
        Task.detached(priority: .userInitiated) {
            var failure: String?
            if FileManager.default.fileExists(atPath: url.path) {
                do { try MonoConverter.convertToMono24(url) } catch { failure = error.localizedDescription }
            }
            let conversionError = failure
            await MainActor.run {
                self.isSaving = false
                if let conversionError { self.errorMessage = String(localized: "Take saved, but not converted to mono: \(conversionError)") }
                self.reloadTakes()
                self.selection = url.path
                self.refreshDevices()
            }
        }
    }

    // MARK: Playback

    func togglePlay(_ id: String) {
        if playingID == id {
            stopPlayback()
            return
        }
        guard !isRecording, let take = takes.first(where: { $0.id == id }) else { return }
        stopPlayback()
        do {
            let newPlayer = try AVAudioPlayer(contentsOf: take.url)
            newPlayer.delegate = self
            newPlayer.play()
            player = newPlayer
            playingID = id
            playDuration = newPlayer.duration
            playPosition = 0
            selection = id
            playTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let player = self.player else { return }
                    self.playPosition = player.currentTime
                }
            }
        } catch {
            errorMessage = String(localized: "Could not play the take: \(error.localizedDescription)")
        }
    }

    func playSelected() {
        guard let id = selection ?? takes.first?.id else { return }
        togglePlay(id)
    }

    func seek(to time: TimeInterval) {
        player?.currentTime = time
        playPosition = time
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        playTimer?.invalidate()
        playTimer = nil
        playingID = nil
        playPosition = 0
    }

    // MARK: Deleting

    func moveToTrash(_ id: String) {
        guard let index = takes.firstIndex(where: { $0.id == id }) else { return }
        if playingID == id { stopPlayback() }
        do {
            try FileManager.default.trashItem(at: takes[index].url, resultingItemURL: nil)
        } catch {
            errorMessage = String(localized: "Could not move to Trash: \(error.localizedDescription)")
            return
        }
        let neighbor = takes.indices.contains(index + 1) ? takes[index + 1].id : (index > 0 ? takes[index - 1].id : nil)
        reloadTakes()
        selection = neighbor
    }

    func trashSelected() {
        guard let selection else { return }
        moveToTrash(selection)
    }

    // MARK: Events

    private func observeNotifications() {
        let center = NotificationCenter.default
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, !self.micDenied else { return }
                    self.refreshDevices()
                }
            })
        }
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reloadTakes() }
        })
    }

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.handleKey(event) ? nil : event }
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let window = event.window, window.isKeyWindow, !(window is NSPanel), window.attachedSheet == nil,
              !(window.firstResponder is NSText) else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let character = event.charactersIgnoringModifiers?.lowercased()
        let isRecordKey = event.keyCode == 15 || character == "r" || character == "к"
        if isRecordKey && modifiers.isEmpty {
            toggleRecording()
        } else if event.keyCode == 49 && modifiers.isEmpty {
            if isRecording { stopRecording() } else { playSelected() }
        } else if event.keyCode == 51 && modifiers == .command {
            trashSelected()
        } else {
            return false
        }
        return true
    }
}

extension RecorderModel: AVCaptureFileOutputRecordingDelegate {
    nonisolated func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        var failure: String?
        if let error {
            let finished = (error as NSError).userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? false
            if !finished { failure = error.localizedDescription }
        }
        Task { @MainActor in self.recordingFinished(url: outputFileURL, failure: failure) }
    }
}

extension RecorderModel: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finished = ObjectIdentifier(player)
        Task { @MainActor in
            if let current = self.player, ObjectIdentifier(current) == finished { self.stopPlayback() }
        }
    }
}
