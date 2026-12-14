import AppKit
import UniformTypeIdentifiers

final class FlippedDocumentView: NSView { override var isFlipped: Bool { true } }

private let background = NSColor(calibratedRed: 0.065, green: 0.075, blue: 0.10, alpha: 1)
private let surface = NSColor(calibratedRed: 0.105, green: 0.12, blue: 0.155, alpha: 1)
private let muted = NSColor(calibratedRed: 0.64, green: 0.68, blue: 0.76, alpha: 1)
private let accent = NSColor(calibratedRed: 0.70, green: 0.66, blue: 1, alpha: 1)

private func label(_ text: String, size: CGFloat = 14, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
    let result = NSTextField(labelWithString: text)
    result.font = .systemFont(ofSize: size, weight: weight)
    result.textColor = color
    result.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return result
}

private func stack(_ views: [NSView], vertical: Bool = true, spacing: CGFloat = 10) -> NSStackView {
    let result = NSStackView(views: views)
    result.orientation = vertical ? .vertical : .horizontal
    result.alignment = vertical ? .leading : .centerY
    result.spacing = spacing
    return result
}

final class DropZone: NSView {
    var onFiles: (([URL]) -> Void)?
    var highlighted = false { didSet { needsDisplay = true } }
    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Audio file drop area")
        setAccessibilityHelp("Drop one WAV or MP3 file here or use Choose Audio.")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: 16, yRadius: 16)
        (highlighted ? accent.withAlphaComponent(0.13) : surface).setFill()
        path.fill()
        (highlighted ? accent : NSColor.white.withAlphaComponent(0.22)).setStroke()
        path.lineWidth = highlighted ? 2 : 1
        path.setLineDash([6, 5], count: 2, phase: 0)
        path.stroke()
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) else { return [] }
        highlighted = true
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { highlighted ? .copy : [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { highlighted = false }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        inspectDrop(sender.draggingPasteboard)
    }
    func inspectDrop(_ pasteboard: NSPasteboard) -> Bool {
        highlighted = false
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !files.isEmpty else { return false }
        onFiles?(files)
        return true
    }
    override func concludeDragOperation(_ sender: NSDraggingInfo?) { highlighted = false }
}

final class MetricCard: NSView {
    let value = label("—", size: 28, weight: .semibold)
    let detail = label("", size: 13, color: muted)
    init(_ title: String, placeholder: String, compact: Bool = false) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = surface.cgColor
        layer?.cornerRadius = 12
        let content = stack([label(title, size: 14, color: muted), value, detail], spacing: 5)
        detail.stringValue = placeholder
        if compact { value.font = .systemFont(ofSize: 22, weight: .semibold) }
        let padding: CGFloat = compact ? 10 : 15
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            content.topAnchor.constraint(equalTo: topAnchor, constant: padding),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),
            heightAnchor.constraint(equalToConstant: compact ? 96 : 112)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    let integrated = MetricCard("Integrated loudness", placeholder: "LUFS · full-file gated loudness")
    let truePeak = MetricCard("True peak", placeholder: "dBTP · full-file maximum")
    let duration = MetricCard("Duration", placeholder: "Minutes, seconds", compact: true)
    let sampleRate = MetricCard("Sample rate", placeholder: "Sample frames per second", compact: true)
    let bitDepth = MetricCard("Bit depth", placeholder: "Resolution per sample", compact: true)
    let channels = MetricCard("Channels", placeholder: "Mono, stereo, or multichannel", compact: true)
    let filename = label("Your export details will appear here", size: 16, weight: .medium)
    let fileDetails = label("Choose one WAV or MP3 file to get started.", size: 14, color: muted)
    let status = label("Full-file loudness and true peak for mono and stereo exports.", size: 14, color: muted)
    let copyButton = NSButton(title: "Copy report", target: nil, action: nil)
    let cancelButton = NSButton(title: "Cancel scan", target: nil, action: nil)
    let progressBar = NSProgressIndicator()
    let analysisQueue = DispatchQueue(label: "local.audioexportchecker.analysis", qos: .userInitiated)
    var currentJob: AnalysisJob?
    var lastAnalysis: AudioAnalysis?
    var lastInfo: AudioInfo?
    var generation = 0
    var pendingFiles: [URL] = []
    var testing = false
    var dropZone: DropZone!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(testing ? .prohibited : .regular)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        createMenu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 820),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Audio Export Checker"
        window.minSize = NSSize(width: 640, height: 680)
        window.backgroundColor = background
        window.isReleasedWhenClosed = false
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        window.contentView = scroll
        let root = FlippedDocumentView()
        root.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = root
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            root.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            root.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])

        let waveform = NSImageView(image: NSImage(systemSymbolName: "waveform", accessibilityDescription: "Audio Export Checker")!)
        waveform.contentTintColor = accent
        waveform.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 28, weight: .medium)
        let heading = stack([label("Audio Export Checker", size: 27, weight: .bold),
                             label("Check the file you’re actually releasing.", size: 16, color: muted),
                             label("Built by JermBubble", size: 13, weight: .medium, color: accent)], spacing: 6)
        let header = stack([waveform, heading], vertical: false, spacing: 16)

        let drop = DropZone(frame: .zero)
        dropZone = drop
        drop.onFiles = { [weak self] in self?.accept($0) }
        let choose = NSButton(title: "Choose Audio…", target: self, action: #selector(chooseFile))
        choose.bezelStyle = .rounded
        choose.controlSize = .large
        choose.bezelColor = accent
        choose.keyEquivalent = "o"
        choose.keyEquivalentModifierMask = .command
        let demo = NSButton(title: "Try demo", target: self, action: #selector(tryDemo))
        demo.bezelStyle = .rounded
        demo.controlSize = .large
        let actions = stack([choose, demo], vertical: false, spacing: 12)
        let dropTitle = label("Drop a WAV or MP3 here", size: 22, weight: .semibold)
        let dropContent = stack([dropTitle, label("Measure the whole file. Keep your audio untouched.", size: 15, color: muted), actions], spacing: 10)
        dropContent.alignment = .centerX
        dropContent.translatesAutoresizingMaskIntoConstraints = false
        drop.addSubview(dropContent)
        NSLayoutConstraint.activate([
            drop.heightAnchor.constraint(equalToConstant: 144),
            dropContent.centerXAnchor.constraint(equalTo: drop.centerXAnchor),
            dropContent.centerYAnchor.constraint(equalTo: drop.centerYAnchor),
            dropContent.leadingAnchor.constraint(greaterThanOrEqualTo: drop.leadingAnchor, constant: 16),
            dropContent.trailingAnchor.constraint(lessThanOrEqualTo: drop.trailingAnchor, constant: -16)
        ])

        filename.lineBreakMode = .byTruncatingMiddle
        filename.maximumNumberOfLines = 1
        fileDetails.lineBreakMode = .byTruncatingMiddle
        let fileHeader = stack([filename, fileDetails], spacing: 6)
        let loudnessRow = stack([integrated, truePeak], vertical: false, spacing: 12)
        let topRow = stack([duration, sampleRate], vertical: false, spacing: 12)
        let bottomRow = stack([bitDepth, channels], vertical: false, spacing: 12)
        topRow.distribution = .fillEqually
        bottomRow.distribution = .fillEqually
        loudnessRow.distribution = .fillEqually
        status.maximumNumberOfLines = 3
        status.lineBreakMode = .byWordWrapping
        copyButton.target = self
        copyButton.action = #selector(copyReport)
        copyButton.bezelStyle = .rounded
        copyButton.isEnabled = false
        cancelButton.target = self
        cancelButton.action = #selector(cancelScan)
        cancelButton.bezelStyle = .rounded
        cancelButton.isEnabled = false
        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 1
        progressBar.style = .bar
        progressBar.heightAnchor.constraint(equalToConstant: 10).isActive = true
        let footer = stack([copyButton, cancelButton, label("Files stay on this Mac.", size: 14, color: muted)], vertical: false, spacing: 16)
        let content = stack([header, drop, fileHeader, progressBar, loudnessRow, topRow, bottomRow, status, footer], spacing: 14)
        content.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(content)
        let bottom = content.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -26)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 30),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -30),
            content.topAnchor.constraint(equalTo: root.topAnchor, constant: 28), bottom
        ])
        for view in [drop, fileHeader, progressBar, loudnessRow, topRow, bottomRow, status] {
            view.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        }
        window.center()
        if !testing {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        if !pendingFiles.isEmpty { accept(pendingFiles); pendingFiles = [] }
    }

    func createMenu() {
        let menu = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Audio Export Checker", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        menu.addItem(appItem)
        let fileMenu = NSMenu(title: "File")
        let openItem = fileMenu.addItem(withTitle: "Choose Audio…", action: #selector(chooseFile), keyEquivalent: "o")
        openItem.target = self
        let fileItem = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        fileItem.submenu = fileMenu
        menu.addItem(fileItem)
        NSApp.mainMenu = menu
    }

    @objc func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose a WAV or MP3 export"
        panel.allowedContentTypes = [.wav, .mp3]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK, let url = panel.url { self?.accept([url]) }
        }
    }

    @objc func tryDemo() {
        if let demo = Bundle.main.url(forResource: "demo_48k_24bit_stereo", withExtension: "wav") { accept([demo]) }
        else { showError("The bundled demo is missing. Choose a WAV or MP3 file from your Mac instead.") }
    }

    func accept(_ files: [URL]) {
        currentJob?.cancel()
        generation += 1
        let currentGeneration = generation
        guard files.count == 1, let url = files.first else { showError("Please drop one WAV or MP3 file at a time."); return }
        clearReport()
        let job = AnalysisJob()
        currentJob = job
        cancelButton.isEnabled = true
        progressBar.doubleValue = 0
        filename.stringValue = "Analyzing \(url.lastPathComponent)…"
        status.textColor = muted
        status.stringValue = "Scanning the full file for integrated loudness and true peak…"
        analysisQueue.async {
            let result = Result { try LoudnessAnalyzer.analyze(url, job: job) { fraction in
                DispatchQueue.main.async { [weak self] in
                    guard let self = self, self.generation == currentGeneration else { return }
                    self.progressBar.doubleValue = fraction
                    self.status.stringValue = "Scanning the full file… \(Int(fraction * 100))%"
                }
            } }
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.generation == currentGeneration else { return }
                switch result {
                case .success(let analysis): self.show(analysis, url: url)
                case .failure(let error): self.showError(error.localizedDescription)
                }
            }
        }
    }

    func clearReport() {
        lastInfo = nil
        lastAnalysis = nil
        copyButton.isEnabled = false
        cancelButton.isEnabled = false
        progressBar.doubleValue = 0
        integrated.value.stringValue = "—"; integrated.detail.stringValue = "LUFS · full-file gated loudness"
        truePeak.value.stringValue = "—"; truePeak.detail.stringValue = "dBTP · full-file maximum"
        truePeak.value.textColor = .labelColor
        duration.value.stringValue = "—"; duration.detail.stringValue = "Minutes, seconds"
        sampleRate.value.stringValue = "—"; sampleRate.detail.stringValue = "Sample frames per second"
        bitDepth.value.stringValue = "—"; bitDepth.detail.stringValue = "Resolution per sample"
        channels.value.stringValue = "—"; channels.detail.stringValue = "Mono, stereo, or multichannel"
        fileDetails.stringValue = "Choose one WAV or MP3 file to inspect."
        filename.toolTip = nil
        fileDetails.toolTip = nil
    }

    func show(_ analysis: AudioAnalysis, url: URL) {
        let info = analysis.audio
        lastInfo = info
        lastAnalysis = analysis
        cancelButton.isEnabled = false
        progressBar.doubleValue = 1
        filename.stringValue = info.filename
        filename.toolTip = url.path
        fileDetails.stringValue = "\(info.sample_format)  ·  \(info.sizeLabel)"
        fileDetails.toolTip = url.path
        duration.value.stringValue = info.durationLabel
        duration.detail.stringValue = String(format: "%.3f seconds", info.duration_seconds)
        sampleRate.value.stringValue = info.rateLabel
        sampleRate.detail.stringValue = "\(info.sample_rate_hz) Hz"
        bitDepth.value.stringValue = info.depthLabel
        if let bits = info.container_bits {
            bitDepth.detail.stringValue = info.valid_bits == bits ? info.sample_format : "In a \(bits)-bit container"
        } else { bitDepth.detail.stringValue = "No PCM bit depth" }
        channels.value.stringValue = info.channelLabel
        channels.detail.stringValue = "\(info.channels) audio \(info.channels == 1 ? "channel" : "channels")"
        status.textColor = muted
        if let loudness = analysis.loudness {
            integrated.value.stringValue = loudness.integratedLabel
            integrated.detail.stringValue = "LUFS · full-file gated loudness"
            truePeak.value.stringValue = loudness.truePeakLabel
            truePeak.detail.stringValue = "dBTP · full-file maximum"
            status.stringValue = loudness.note
            if let peak = loudness.true_peak_dbtp, peak > 0 {
                truePeak.value.textColor = .systemOrange
                status.stringValue = "True peak exceeds 0 dBTP. Review this export for overs. " + loudness.note
            }
        } else { status.stringValue = analysis.measurement_error ?? "Loudness measurement was unavailable." }
        copyButton.isEnabled = true
    }

    func showError(_ message: String) {
        clearReport()
        filename.stringValue = "Couldn’t inspect this file"
        status.textColor = NSColor(calibratedRed: 1, green: 0.62, blue: 0.60, alpha: 1)
        status.stringValue = message
    }

    @objc func copyReport() {
        guard let analysis = lastAnalysis else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(analysis.report, forType: .string)
    }

    @objc func cancelScan() {
        currentJob?.cancel()
        generation += 1
        clearReport()
        filename.stringValue = "Scan cancelled"
        status.textColor = muted
        status.stringValue = "Choose another file whenever you’re ready."
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let urls = filenames.map { URL(fileURLWithPath: $0) }
        if window == nil { pendingFiles = urls } else { accept(urls) }
        sender.reply(toOpenOrPrint: .success)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { currentJob?.cancel(); return true }
}

@main
struct AudioExportChecker {
    static func main() {
        if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--ui-self-test" {
            runUITest(demoPath: CommandLine.arguments[2], imagePath: CommandLine.arguments[3])
            return
        }
        if CommandLine.arguments.count > 1, ["--inspect", "--analyze"].contains(CommandLine.arguments[1]) {
            guard CommandLine.arguments.count == 3 else {
                fputs("Usage: AudioExportChecker --inspect|--analyze FILE.wav|FILE.mp3\n", stderr); exit(2)
            }
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let url = URL(fileURLWithPath: CommandLine.arguments[2])
                let data: Data
                if CommandLine.arguments[1] == "--analyze" { data = try encoder.encode(LoudnessAnalyzer.analyze(url)) }
                else { data = try encoder.encode(AudioInspector.inspect(url)) }
                print(String(decoding: data, as: UTF8.self))
            } catch {
                fputs("Could not inspect this file: \(error.localizedDescription)\n", stderr); exit(1)
            }
            return
        }
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    static func runUITest(demoPath: String, imagePath: String) {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        delegate.testing = true
        application.delegate = delegate
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let root = (delegate.window.contentView as! NSScrollView).documentView!
        root.layoutSubtreeIfNeeded()
        func check(_ value: Bool, _ message: String) {
            if !value { fputs("UI test failed: \(message)\n", stderr); exit(1) }
        }
        check(!delegate.copyButton.isEnabled, "Copy should be disabled before inspection")
        let pasteboard = NSPasteboard(name: .init("local.audioexportchecker.test.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.writeObjects([URL(fileURLWithPath: demoPath) as NSURL])
        check(delegate.dropZone.inspectDrop(pasteboard), "Drop area should accept a file URL")
        let deadline = Date().addingTimeInterval(5)
        while delegate.lastInfo == nil && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        check(delegate.lastInfo?.sample_rate_hz == 48000, "Drop should inspect the demo")
        check(delegate.sampleRate.value.stringValue == "48 kHz", "Sample rate card")
        check(delegate.bitDepth.value.stringValue == "24-bit", "Bit depth card")
        check(delegate.channels.value.stringValue == "Stereo", "Channels card")
        check(delegate.copyButton.isEnabled, "Copy should be enabled after inspection")
        root.layoutSubtreeIfNeeded()
        let footer = delegate.copyButton.convert(delegate.copyButton.bounds, to: root)
        check(root.bounds.contains(footer), "Footer should fit inside the window")
        if let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) {
            root.cacheDisplay(in: root.bounds, to: bitmap)
            if let image = bitmap.representation(using: .png, properties: [:]) { try? image.write(to: URL(fileURLWithPath: imagePath)) }
        }
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(fileURLWithPath: demoPath) as NSURL, URL(fileURLWithPath: demoPath) as NSURL])
        check(delegate.dropZone.inspectDrop(pasteboard), "Drop should route multiple files to validation")
        check(delegate.lastInfo == nil && !delegate.copyButton.isEnabled, "Invalid drop should clear stale results")
        check(delegate.status.stringValue.contains("one WAV"), "Multiple-file error should be readable")
        print("UI self-test passed: file drop, result cards, layout, copy state, and invalid-drop recovery.")
        delegate.window.close()
    }
}
