import AppKit
import UniformTypeIdentifiers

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
        setAccessibilityLabel("WAV file drop area")
        setAccessibilityHelp("Drop one WAV file here or use Choose WAV.")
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
    init(_ title: String, placeholder: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = surface.cgColor
        layer?.cornerRadius = 12
        let content = stack([label(title, size: 14, color: muted), value, detail], spacing: 5)
        detail.stringValue = placeholder
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            content.topAnchor.constraint(equalTo: topAnchor, constant: 15),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -15),
            heightAnchor.constraint(equalToConstant: 112)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    let duration = MetricCard("Duration", placeholder: "Minutes, seconds")
    let sampleRate = MetricCard("Sample rate", placeholder: "Sample frames per second")
    let bitDepth = MetricCard("Bit depth", placeholder: "Resolution per sample")
    let channels = MetricCard("Channels", placeholder: "Mono, stereo, or multichannel")
    let filename = label("Your export details will appear here", size: 16, weight: .medium)
    let fileDetails = label("Choose one WAV file to get started.", size: 14, color: muted)
    let status = label("Format details only. Loudness is not measured.", size: 14, color: muted)
    let copyButton = NSButton(title: "Copy report", target: nil, action: nil)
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
        window.minSize = NSSize(width: 640, height: 848)
        window.backgroundColor = background
        window.isReleasedWhenClosed = false
        let root = NSView()
        window.contentView = root

        let waveform = NSImageView(image: NSImage(systemSymbolName: "waveform", accessibilityDescription: "Audio Export Checker")!)
        waveform.contentTintColor = accent
        waveform.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 28, weight: .medium)
        let heading = stack([label("Audio Export Checker", size: 27, weight: .bold),
                             label("A quick look at the details behind your export.", size: 16, color: muted)], spacing: 6)
        let header = stack([waveform, heading], vertical: false, spacing: 16)

        let drop = DropZone(frame: .zero)
        dropZone = drop
        drop.onFiles = { [weak self] in self?.accept($0) }
        let choose = NSButton(title: "Choose WAV…", target: self, action: #selector(chooseFile))
        choose.bezelStyle = .rounded
        choose.controlSize = .large
        choose.bezelColor = accent
        choose.keyEquivalent = "o"
        choose.keyEquivalentModifierMask = .command
        let demo = NSButton(title: "Try demo", target: self, action: #selector(tryDemo))
        demo.bezelStyle = .rounded
        demo.controlSize = .large
        let actions = stack([choose, demo], vertical: false, spacing: 12)
        let dropTitle = label("Drop a WAV file here", size: 22, weight: .semibold)
        let dropContent = stack([dropTitle, label("Read its format. Keep your audio untouched.", size: 15, color: muted), actions], spacing: 14)
        dropContent.alignment = .centerX
        dropContent.translatesAutoresizingMaskIntoConstraints = false
        drop.addSubview(dropContent)
        NSLayoutConstraint.activate([
            drop.heightAnchor.constraint(equalToConstant: 170),
            dropContent.centerXAnchor.constraint(equalTo: drop.centerXAnchor),
            dropContent.centerYAnchor.constraint(equalTo: drop.centerYAnchor),
            dropContent.leadingAnchor.constraint(greaterThanOrEqualTo: drop.leadingAnchor, constant: 16),
            dropContent.trailingAnchor.constraint(lessThanOrEqualTo: drop.trailingAnchor, constant: -16)
        ])

        filename.lineBreakMode = .byTruncatingMiddle
        filename.maximumNumberOfLines = 1
        fileDetails.lineBreakMode = .byTruncatingMiddle
        let fileHeader = stack([filename, fileDetails], spacing: 6)
        let topRow = stack([duration, sampleRate], vertical: false, spacing: 12)
        let bottomRow = stack([bitDepth, channels], vertical: false, spacing: 12)
        topRow.distribution = .fillEqually
        bottomRow.distribution = .fillEqually
        status.maximumNumberOfLines = 3
        status.lineBreakMode = .byWordWrapping
        copyButton.target = self
        copyButton.action = #selector(copyReport)
        copyButton.bezelStyle = .rounded
        copyButton.isEnabled = false
        let footer = stack([copyButton, label("Files stay on this Mac.", size: 14, color: muted)], vertical: false, spacing: 16)
        let content = stack([header, drop, fileHeader, topRow, bottomRow, status, footer], spacing: 16)
        content.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(content)
        let bottom = content.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -26)
        bottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 30),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -30),
            content.topAnchor.constraint(equalTo: root.topAnchor, constant: 28), bottom
        ])
        for view in [drop, fileHeader, topRow, bottomRow, status] {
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
        let openItem = fileMenu.addItem(withTitle: "Choose WAV…", action: #selector(chooseFile), keyEquivalent: "o")
        openItem.target = self
        let fileItem = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        fileItem.submenu = fileMenu
        menu.addItem(fileItem)
        NSApp.mainMenu = menu
    }

    @objc func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose a WAV export"
        panel.allowedContentTypes = [.wav]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK, let url = panel.url { self?.accept([url]) }
        }
    }

    @objc func tryDemo() {
        if let demo = Bundle.main.url(forResource: "demo_48k_24bit_stereo", withExtension: "wav") { accept([demo]) }
        else { showError("The bundled demo is missing. Choose a WAV file from your Mac instead.") }
    }

    func accept(_ files: [URL]) {
        generation += 1
        let currentGeneration = generation
        guard files.count == 1, let url = files.first else { showError("Please drop one WAV file at a time."); return }
        clearReport()
        filename.stringValue = "Reading \(url.lastPathComponent)…"
        status.textColor = muted
        status.stringValue = "Checking file details…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try AudioInspector.inspect(url) }
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.generation == currentGeneration else { return }
                switch result {
                case .success(let info): self.show(info, url: url)
                case .failure(let error): self.showError(error.localizedDescription)
                }
            }
        }
    }

    func clearReport() {
        lastInfo = nil
        copyButton.isEnabled = false
        duration.value.stringValue = "—"; duration.detail.stringValue = "Minutes, seconds"
        sampleRate.value.stringValue = "—"; sampleRate.detail.stringValue = "Sample frames per second"
        bitDepth.value.stringValue = "—"; bitDepth.detail.stringValue = "Resolution per sample"
        channels.value.stringValue = "—"; channels.detail.stringValue = "Mono, stereo, or multichannel"
        fileDetails.stringValue = "Choose one WAV file to inspect."
        filename.toolTip = nil
        fileDetails.toolTip = nil
    }

    func show(_ info: AudioInfo, url: URL) {
        lastInfo = info
        filename.stringValue = info.filename
        filename.toolTip = url.path
        fileDetails.stringValue = "\(info.sample_format)  ·  \(info.sizeLabel)"
        fileDetails.toolTip = url.path
        duration.value.stringValue = info.durationLabel
        duration.detail.stringValue = String(format: "%.3f seconds", info.duration_seconds)
        sampleRate.value.stringValue = info.rateLabel
        sampleRate.detail.stringValue = "\(info.sample_rate_hz) Hz"
        bitDepth.value.stringValue = info.depthLabel
        bitDepth.detail.stringValue = info.valid_bits == info.container_bits ? info.sample_format : "In a \(info.container_bits)-bit container"
        channels.value.stringValue = info.channelLabel
        channels.detail.stringValue = "\(info.channels) audio \(info.channels == 1 ? "channel" : "channels")"
        status.textColor = muted
        status.stringValue = "Format details only. Loudness is not measured."
        copyButton.isEnabled = true
    }

    func showError(_ message: String) {
        clearReport()
        filename.stringValue = "Couldn’t inspect this file"
        status.textColor = NSColor(calibratedRed: 1, green: 0.62, blue: 0.60, alpha: 1)
        status.stringValue = message
    }

    @objc func copyReport() {
        guard let info = lastInfo else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(info.report, forType: .string)
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let urls = filenames.map { URL(fileURLWithPath: $0) }
        if window == nil { pendingFiles = urls } else { accept(urls) }
        sender.reply(toOpenOrPrint: .success)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct AudioExportChecker {
    static func main() {
        if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--ui-self-test" {
            runUITest(demoPath: CommandLine.arguments[2], imagePath: CommandLine.arguments[3])
            return
        }
        if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "--inspect" {
            guard CommandLine.arguments.count == 3 else {
                fputs("Usage: AudioExportChecker --inspect FILE.wav\n", stderr); exit(2)
            }
            do {
                let result = try AudioInspector.inspect(URL(fileURLWithPath: CommandLine.arguments[2]))
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                print(String(decoding: try encoder.encode(result), as: UTF8.self))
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
        let root = delegate.window.contentView!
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
