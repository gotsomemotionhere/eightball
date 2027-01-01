import AppKit
import MetalKit
import QuartzCore

@MainActor
private enum Preference {
    static let size = "diameter"
    static let speed = "rate"
    static let clock = "timeOfDay"
    static let linked = "followCodex"
    static let pinned = "pinnedThread"
    static let answers = "answerStyle"
    static let hints = "spontaneousHints"
    static let sizes = [68, 88, 124, 176]
    static let rates = [65, 100, 135]
    static func load(_ name: String, allowed: [Int], fallback: Int) -> Int {
        let stored = UserDefaults.standard.integer(forKey: name)
        return allowed.contains(stored) ? stored : fallback
    }
}

@MainActor
private final class OrbView: MTKView, MTKViewDelegate {
    private let renderer: LensRenderer
    private var scene: Oracle
    private let link = CodexLink()
    private var text = MenuLanguage.saved()
    // An explicit choice, including standalone mode, survives upgrades.
    private var linked = UserDefaults.standard.object(forKey: Preference.linked) as? Bool ?? true
    private var pinned = UserDefaults.standard.string(forKey: Preference.pinned)
    private var reading: LinkReading?
    private var subscription = 0
    private var frameTime: CFTimeInterval = 0
    private var activeRate = 60
    private var activeUntil: CFTimeInterval = 0
    private var fallbackClock: Timer?
    private var displaysSleeping = false
    private var speed = Preference.load(Preference.speed, allowed: Preference.rates, fallback: 100)
    private var halted = false
    private var grab: (cursor: NSPoint, origin: NSPoint, home: NSPoint)?
    private var shake: Shake?
    private var flow = ShakeFlow()
    private var flight: ShakeReturn?
    private var moving = false
    private var impulse: Double = 0
    private var updateFailed = false

    private static var hour: Int { Calendar.current.component(.hour, from: Date()) }
    private static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(size: CGFloat, renderer: LensRenderer) {
        self.renderer = renderer
        let local = UserDefaults.standard.object(forKey: Preference.clock) as? Bool ?? true
        let style = AnswerStyle(rawValue: UserDefaults.standard.integer(forKey: Preference.answers)) ?? .hints
        scene = Oracle(hour: local ? Self.hour : nil, reducedMotion: Self.reduce, style: style)
        scene.spontaneous = UserDefaults.standard.object(forKey: Preference.hints) as? Bool ?? true
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size), device: renderer.device)
        wantsLayer = true
        colorPixelFormat = .bgra8Unorm
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        if let metal = layer as? CAMetalLayer {
            metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
            metal.maximumDrawableCount = 2
        }
        clearColor = MTLClearColorMake(0, 0, 0, 0)
        framebufferOnly = true
        delegate = self
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Eightball")
        updateLanguage()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(updateTiming),
                           name: .NSProcessInfoPowerStateDidChange, object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(updateTiming),
                              name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displayPowerChanged(_:)),
                              name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displayPowerChanged(_:)),
                              name: NSWorkspace.screensDidWakeNotification, object: nil)
        updateTiming()
        followCodex()
    }

    private func updateLanguage() {
        setAccessibilityHelp(text("Click or shake for an answer. Drag to move. Right-click for settings."))
        setAccessibilityValue(summary)
    }

    @objc private func chooseLanguage(_ item: NSMenuItem) {
        guard let choice = MenuLanguage(rawValue: item.tag) else { return }
        text = choice
        text.save()
        updateLanguage()
    }

    private var summary: String {
        if scene.answering {
            guard let words = scene.whisper else { return text("Thinking…") }
            return text("Hint") + " · \(words.top) \(words.bottom)"
        }
        if let reaction = scene.preview {
            return text("Preview") + " · \(text(reaction.title))"
        }
        guard linked else { return text("Standalone mode") }
        guard let reading else { return text("Connecting to Codex…") }
        if reading.activeCount > 1 && pinned == nil {
            return "\(text(reading.detail)) · \(text("active")) \(reading.activeCount)"
        }
        return text(reading.detail)
    }

    private func followCodex() {
        scene.finishWish()
        if scene.preview != nil { scene.setPreview(nil) }
        subscription += 1
        link.stop()
        reading = nil
        setAccessibilityValue(summary)
        guard linked else {
            scene.setState(nil)
            return
        }
        link.start(pinned: pinned) { [weak self, subscription] next in
            guard let self, self.subscription == subscription else { return }
            let changed = self.reading?.state != next.state || self.reading?.completionID != next.completionID
                || self.reading?.startedAt != next.startedAt
            self.reading = next
            if changed {
                self.scene.setState(next.state, completionID: next.completionID,
                                    startedAt: self.pinned == nil ? next.startedAt : nil)
            }
            self.setAccessibilityValue(self.summary)
        }
    }

    @objc private func toggleLink() {
        linked.toggle()
        UserDefaults.standard.set(linked, forKey: Preference.linked)
        followCodex()
    }

    @objc private func togglePin(_ sender: NSMenuItem) {
        // Pin the chat shown when the menu opened, even if another chat started since.
        if pinned != nil {
            pinned = nil
            UserDefaults.standard.removeObject(forKey: Preference.pinned)
        } else if linked, let id = sender.representedObject as? String, !id.isEmpty {
            pinned = id
            UserDefaults.standard.set(id, forKey: Preference.pinned)
        } else {
            return
        }
        followCodex()
    }

    @objc private func displayPowerChanged(_ event: Notification) {
        displaysSleeping = event.name == NSWorkspace.screensDidSleepNotification
        updateTiming()
    }

    required init(coder: NSCoder) { fatalError("Programmatic view only") }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        for event in [NSWindow.didChangeScreenNotification, NSWindow.didChangeOcclusionStateNotification] {
            center.removeObserver(self, name: event, object: nil)
            if let window {
                center.addObserver(self, selector: #selector(updateTiming), name: event, object: window)
            }
        }
        updateTiming()
    }

    @objc fileprivate func updateTiming() {
        scene.reducedMotion = Self.reduce
        let saver = ProcessInfo.processInfo.isLowPowerModeEnabled
        let refresh = window?.screen?.maximumFramesPerSecond ?? 60
        activeRate = scene.reducedMotion ? 24 : (saver ? 30 : max(60, refresh))
        preferredFramesPerSecond = activeRate
        isPaused = halted || displaysSleeping || window?.isVisible != true
        frameTime = 0
        fallbackClock?.invalidate()
        fallbackClock = nil
        guard !isPaused, window?.occlusionState.contains(.visible) != true else { return }
        // A transparent accessory panel can start ordered in but reported as
        // occluded. MetalKit withholds its first display-link tick in that case.
        // Redraw only while that condition persists and native ticks are absent.
        let fallbackRate = min(preferredFramesPerSecond, saver ? 18 : 30)
        let timer = Timer(timeInterval: 1.0 / Double(fallbackRate), target: self,
                          selector: #selector(drawIfStalled(_:)), userInfo: nil, repeats: true)
        fallbackClock = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func drawIfStalled(_ timer: Timer) {
        let now = CACurrentMediaTime()
        guard !isPaused, window?.isVisible == true,
              window?.occlusionState.contains(.visible) != true else {
            timer.invalidate()
            fallbackClock = nil
            return
        }
        if now - frameTime > timer.timeInterval * 0.80 { draw() }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        // A drag can end in a gap between displays, with no drawable available.
        if let flight {
            let next = scene.reducedMotion || halted ? flight.home : flight.position(at: now)
            if next == flight.home { self.flight = nil }
            if window?.frame.origin != next { window?.setFrameOrigin(next) }
        }
        guard !updateFailed, let drawable = view.currentDrawable else { return }
        // Avoid a large time step after sleep, a menu interaction or display change.
        let dt = halted || frameTime == 0 ? 0 : min(0.075, now - frameTime)
        frameTime = now
        let previousPreview = scene.preview
        let previousWhisper = scene.whisper
        let wasAnswering = scene.answering
        let pointer = cursorDirection()
        let charge = shake?.charge(at: now) ?? 0
        var pose = scene.advance(dt * Double(speed) / 100, hour: Self.hour,
                                 pointer: pointer, inertia: impulse, charge: charge, realStep: dt)
        pose.shake = flow.advance(dt, cursor: shake?.cursor, charge: max(charge, scene.residualSwirl),
                                  reducedMotion: scene.reducedMotion)
        // Preserve full refresh during gestures, inscriptions and active work.
        // Give pointer inertia time to settle before coasting at 30 Hz.
        if !scene.resting || grab != nil || flight != nil || pointer != .zero { activeUntil = now + 1.25 }
        let rate = now < activeUntil ? activeRate : min(30, activeRate)
        if preferredFramesPerSecond != rate { preferredFramesPerSecond = rate }
        if previousPreview != scene.preview || previousWhisper != scene.whisper || wasAnswering != scene.answering {
            setAccessibilityValue(summary)
        }
        impulse *= exp(-dt / 0.105)
        do {
            let command = try renderer.draw(pose, into: drawable.texture)
            command.present(drawable)
            command.commit()
        } catch {
            updateFailed = true
            isPaused = true
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
        }
    }

    private func cursorDirection() -> SIMD2<Double> {
        guard let frame = window?.frame, !moving, flight == nil, !scene.reducedMotion else { return .zero }
        let p = NSEvent.mouseLocation
        let d = SIMD2<Double>(p.x - frame.midX, p.y - frame.midY)
        let distance = simd_length(d)
        return d * (max(0, 1 - distance / 370) / max(60, distance))
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        guard let window else { return }
        // Pair each position with its event timestamp, even during a fast reversal.
        let p = window.convertPoint(toScreen: event.locationInWindow)
        let origin = window.frame.origin
        grab = (p, origin, flight?.home ?? origin)
        flight = nil
        shake = Shake(at: .init(p.x, p.y), time: event.timestamp, diameter: window.frame.width)
        moving = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let (start, origin, _) = grab, let window else { return }
        let p = window.convertPoint(toScreen: event.locationInWindow)
        let dx = p.x - start.x, dy = p.y - start.y
        if !moving && hypot(dx, dy) < 3 { return }
        moving = true
        shake?.move(to: .init(p.x, p.y), time: event.timestamp)
        if halted, shake?.ready == true { togglePause() }
        let next = NSPoint(x: origin.x + dx, y: origin.y + dy)
        let step = next.x - window.frame.minX
        let lift = next.y - window.frame.minY
        impulse = max(-1, min(1, (abs(step) > abs(lift) ? step : lift) / 12))
        window.setFrameOrigin(next)
    }

    override func mouseUp(with event: NSEvent) {
        guard let home = grab?.home, let window else { return }
        grab = nil
        defer { shake = nil }
        guard moving else {
            returnHome(to: home)
            respond()
            return
        }
        moving = false
        // Mouse-up can carry the final reversal when drag events were coalesced.
        let p = window.convertPoint(toScreen: event.locationInWindow)
        shake?.move(to: .init(p.x, p.y), time: event.timestamp)
        guard let shake, shake.ready else {
            confineToDisplay()
            return
        }
        if halted { togglePause() }
        returnHome(to: home)
        scene.shake(direction: shake.direction)
        setAccessibilityValue(summary)
    }

    private func returnHome(to home: NSPoint) {
        guard let window, window.frame.origin != home else { return }
        if scene.reducedMotion {
            window.setFrameOrigin(home)
        } else {
            flight = ShakeReturn(from: window.frame.origin, home: home, start: CACurrentMediaTime())
        }
    }

    private func finishReturn() {
        guard let flight else { return }
        self.flight = nil
        window?.setFrameOrigin(flight.home)
    }

    private func confineToDisplay(size: CGFloat? = nil) {
        guard let window, let area = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        let s = size ?? window.frame.width
        let x = min(max(area.minX, window.frame.midX - s/2), area.maxX - s)
        let y = min(max(area.minY, window.frame.midY - s/2), area.maxY - s)
        window.setFrame(NSRect(x: x, y: y, width: s, height: s), display: true)
        if halted { draw() }
    }

    override func accessibilityPerformPress() -> Bool { respond(); return true }

    @objc private func respond() {
        if halted { togglePause() }
        scene.ask()
        setAccessibilityValue(summary)
    }

    @objc private func demonstrate(_ item: NSMenuItem) {
        if halted { togglePause() }
        if item.tag < 0 {
            scene.setPreview(OrbState.reactions.first, tour: true)
        } else if OrbState.reactions.indices.contains(item.tag) {
            scene.setPreview(OrbState.reactions[item.tag])
        }
        setAccessibilityValue(summary)
    }

    @objc private func togglePause() {
        finishReturn()
        halted.toggle()
        updateTiming()
    }

    @objc private func resize(_ sender: NSMenuItem) {
        finishReturn()
        confineToDisplay(size: CGFloat(sender.tag))
        UserDefaults.standard.set(sender.tag, forKey: Preference.size)
    }

    @objc private func changeRate(_ sender: NSMenuItem) {
        speed = sender.tag
        UserDefaults.standard.set(speed, forKey: Preference.speed)
    }

    @objc private func toggleClock() {
        scene.contextual.toggle()
        UserDefaults.standard.set(scene.contextual, forKey: Preference.clock)
    }

    @objc private func chooseAnswers(_ item: NSMenuItem) {
        guard let style = AnswerStyle(rawValue: item.tag), style != scene.style else { return }
        scene.finishWish()
        scene.style = style
        UserDefaults.standard.set(style.rawValue, forKey: Preference.answers)
        setAccessibilityValue(summary)
    }

    @objc private func toggleHints() {
        scene.spontaneous.toggle()
        UserDefaults.standard.set(scene.spontaneous, forKey: Preference.hints)
    }

    @objc private func quit() {
        link.stop()
        NSApp.terminate(nil)
    }

    @objc private func toggleLaunch() { AutoLaunch.shared.toggle() }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        @discardableResult
        func action(_ title: String, _ selector: Selector, on: Bool = false,
                    tag: Int = 0, parent: NSMenu? = nil, help: String? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: text(title), action: selector, keyEquivalent: "")
            item.toolTip = help.map { text($0) }
            item.tag = tag
            item.target = self
            item.state = on ? .on : .off
            (parent ?? menu).addItem(item)
            return item
        }
        func section(_ key: String) -> NSMenu {
            let name = text(key)
            let entry = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            menu.addItem(entry)
            let submenu = NSMenu(title: name)
            entry.submenu = submenu
            return submenu
        }
        let status = NSMenuItem(title: summary, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        action("Follow Codex", #selector(toggleLink), on: linked,
               help: "Read local task status and IDs. Message text stays private.")
        action(AutoLaunch.shared.needsApproval ? "Allow launch with Codex…" :
                   "Open and quit with Codex", #selector(toggleLaunch), on: AutoLaunch.shared.enabled,
               help: "The orb follows Codex launches and quits. Closing a window keeps it open.")
        if let id = pinned ?? reading?.threadID, !id.isEmpty {
            let title = pinned == nil ? "Pin current chat" : "Unpin chat"
            let pin = action(title, #selector(togglePin(_:)))
            pin.title += " · …\(id.suffix(5))"
            pin.representedObject = id
        }
        menu.addItem(.separator())
        let tapAction: String
        if scene.preview != nil { tapAction = "End preview" }
        else if scene.answering { tapAction = "End prediction" }
        else if scene.style != .classic && reading?.state != .waiting { tapAction = "Ask the orb" }
        else { tapAction = !linked || reading?.state == .idle ? "Another answer" : "Nod" }
        action(tapAction, #selector(respond), help: "Shake the orb back and forth, then release for a Route 60 answer.")
        let styles = section("Answers")
        for style in AnswerStyle.allCases {
            action(style.title, #selector(chooseAnswers(_:)), on: scene.style == style,
                   tag: style.rawValue, parent: styles)
        }
        if scene.style != .classic {
            styles.addItem(.separator())
            action("Show hints when idle", #selector(toggleHints), on: scene.spontaneous, parent: styles)
        }
        let reactions = section("Preview reactions")
        action("Play all", #selector(demonstrate(_:)), tag: -1, parent: reactions)
        reactions.addItem(.separator())
        for (index, reaction) in OrbState.reactions.enumerated() {
            let item = action(reaction.title, #selector(demonstrate(_:)), on: scene.preview == reaction,
                              tag: index, parent: reactions)
            item.title += "  ·  \(reaction.caption.top) \(reaction.caption.bottom)"
        }
        action(halted ? "Resume" : "Pause", #selector(togglePause))
        action("Time-of-day phrases", #selector(toggleClock), on: scene.contextual)
        menu.addItem(.separator())
        func options(_ heading: String, _ names: [String], _ tags: [Int], _ selected: Int, _ selector: Selector) {
            let group = section(heading)
            for (title, tag) in zip(names, tags) {
                action(title, selector, on: selected == tag, tag: tag, parent: group)
            }
        }
        options("Size", ["Mini", "Small", "Medium", "Large"], Preference.sizes, Int(bounds.width), #selector(resize(_:)))
        options("Speed", ["Slow", "Normal", "Fast"], Preference.rates, speed, #selector(changeRate(_:)))
        let languages = MenuLanguage.allCases
        options("Language", languages.map(\.name), languages.map(\.rawValue), text.rawValue, #selector(chooseLanguage(_:)))
        menu.addItem(.separator())
        action("Quit Eightball", #selector(quit))
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}

@main
@MainActor
final class Desktop: NSObject, NSApplicationDelegate {
    private var panel: NSPanel?

    @objc private func clientQuit(_ event: Notification) {
        guard let client = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              client.bundleIdentifier == LaunchRule.client else { return }
        let other = NSRunningApplication.runningApplications(withBundleIdentifier: LaunchRule.client)
            .contains { !$0.isTerminated && $0.processIdentifier != client.processIdentifier }
        if LaunchRule.shouldQuit(after: client.bundleIdentifier, paired: AutoLaunch.shared.enabled,
                                 anotherClientOpen: other) {
            NSApp.terminate(nil)
        }
    }

    static func main() {
        AutoLaunch.shared.configureIfRequested(Array(CommandLine.arguments.dropFirst()))
        let app = NSApplication.shared
        let instance = Desktop()
        app.setActivationPolicy(.accessory)
        app.delegate = instance
        withExtendedLifetime(instance) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            guard let screen = NSScreen.main,
                  let shader = Bundle.main.url(forResource: "Lens", withExtension: "metal")
            else { throw OrbError(String(localized: "No display or Metal shader available.")) }
            let renderer = try LensRenderer(shaderURL: shader)
            let area = screen.visibleFrame
            let size = CGFloat(Preference.load(Preference.size, allowed: Preference.sizes, fallback: 88))
            let rect = NSRect(x: max(area.minX, area.maxX-size-175), y: area.minY+24,
                              width: size, height: size)
            let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            self.panel = panel
            panel.title = "Eightball"
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .floating
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            let orb = OrbView(size: size, renderer: renderer)
            panel.contentView = orb
            panel.orderFrontRegardless()
            orb.updateTiming()
            orb.draw()
            AutoLaunch.shared.applyFirstLaunchDefault()
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(clientQuit),
                name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        } catch {
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
        }
    }
}
