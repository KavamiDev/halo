// Halo : assombrit tout l'écran sauf une zone autour de la souris.
// App de barre de menu, réglages (rayon, fondu, assombrissement) dans le menu.

import AppKit
import Carbon.HIToolbox

// MARK: - Réglages (sauvegardés dans UserDefaults)

final class Settings {
    static let shared = Settings()
    private let d = UserDefaults.standard

    private func value(_ key: String, _ def: Double) -> Double {
        d.object(forKey: key) as? Double ?? def
    }

    /// Rayon de la zone parfaitement nette (points).
    var radius: CGFloat {
        get { CGFloat(value("radius", 200)) }
        set { d.set(Double(newValue), forKey: "radius") }
    }
    /// Largeur du dégradé entre la zone claire et la zone sombre (points).
    var fade: CGFloat {
        get { CGFloat(value("fade", 200)) }
        set { d.set(Double(newValue), forKey: "fade") }
    }
    /// Assombrissement hors de la zone claire (0 à 1).
    var darkness: CGFloat {
        get { CGFloat(value("darkness", 0.6)) }
        set { d.set(Double(newValue), forKey: "darkness") }
    }
    var enabled: Bool {
        get { d.object(forKey: "enabled") as? Bool ?? true }
        set { d.set(newValue, forKey: "enabled") }
    }
}

// MARK: - Fenêtre de voile (une par écran)

final class OverlayWindow: NSWindow {
    private let container = NSView()
    private let dimView = NSView()
    /// Masque : transparent autour de la souris (clair), opaque ailleurs (sombre).
    /// Une petite image ronde en dégradé + 4 rectangles pleins autour d'elle :
    /// les rectangles ne coûtent rien, et l'image ne fait que la taille du cercle.
    private let maskRoot = CALayer()
    private let circle = CALayer()
    private let sides = (0..<4).map { _ in CALayer() }
    private var outerRadius: CGFloat = 0
    private var lastPoint = CGPoint(x: -1, y: -1)
    private let targetScreen: NSScreen

    init(screen: NSScreen) {
        targetScreen = screen
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true          // les clics passent à travers
        // Au-dessus des fenêtres et de la barre de menu, mais sous les menus déroulants :
        // le menu de réglages reste net et lisible.
        level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isReleasedWhenClosed = false

        let bounds = NSRect(origin: .zero, size: screen.frame.size)
        container.frame = bounds
        container.wantsLayer = true
        contentView = container


        dimView.frame = bounds
        dimView.autoresizingMask = [.width, .height]
        dimView.wantsLayer = true
        container.addSubview(dimView)

        maskRoot.frame = bounds
        circle.contentsScale = screen.backingScaleFactor
        maskRoot.addSublayer(circle)
        for side in sides {
            side.backgroundColor = NSColor.black.cgColor
            maskRoot.addSublayer(side)
        }
        container.layer?.mask = maskRoot

        applySettings()
    }

    /// Redessine le cercle en dégradé après un changement de réglage.
    func applySettings() {
        let s = Settings.shared
        outerRadius = ceil(s.radius + s.fade)
        let scale = targetScreen.backingScaleFactor
        let px = Int(outerRadius * 2 * scale)

        // Image en niveaux d'alpha seulement (1 octet par pixel).
        guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return }
        let inner = Double(s.radius / outerRadius)
        var alphas: [CGFloat] = [0, 0]
        var locations: [CGFloat] = [0, CGFloat(inner)]
        let steps = 12
        for i in 1...steps {
            let t = Double(i) / Double(steps)
            alphas.append(CGFloat(t * t * (3 - 2 * t))) // fondu en S (smoothstep)
            locations.append(CGFloat(inner + (1 - inner) * t))
        }
        let components: [CGFloat] = alphas.flatMap { [0, $0] } // (gris, alpha)
        if let gradient = CGGradient(colorSpace: CGColorSpaceCreateDeviceGray(), colorComponents: components,
                                     locations: locations, count: alphas.count) {
            let c = CGPoint(x: px / 2, y: px / 2)
            ctx.drawRadialGradient(gradient, startCenter: c, startRadius: 0, endCenter: c,
                                   endRadius: CGFloat(px) / 2, options: [.drawsAfterEndLocation])
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        circle.contents = ctx.makeImage()
        dimView.layer?.backgroundColor = NSColor.black.withAlphaComponent(s.darkness).cgColor
        CATransaction.commit()
        lastPoint = CGPoint(x: -1, y: -1)
    }

    /// Place la zone nette sur la souris (coordonnées globales).
    func follow(mouse global: NSPoint) {
        // Arrondi au point près : évite les fines lignes entre le cercle et les rectangles.
        let p = CGPoint(x: (global.x - targetScreen.frame.minX).rounded(),
                        y: (global.y - targetScreen.frame.minY).rounded())
        guard p != lastPoint else { return }
        lastPoint = p
        let r = outerRadius
        let w = maskRoot.bounds.width, h = maskRoot.bounds.height
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        circle.frame = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
        sides[0].frame = CGRect(x: -1, y: -1, width: max(p.x - r + 1, 0), height: h + 2)          // gauche
        sides[1].frame = CGRect(x: p.x + r, y: -1, width: max(w - p.x - r + 1, 0), height: h + 2) // droite
        sides[2].frame = CGRect(x: p.x - r, y: -1, width: 2 * r, height: max(p.y - r + 1, 0))     // bas
        sides[3].frame = CGRect(x: p.x - r, y: p.y + r, width: 2 * r, height: max(h - p.y - r + 1, 0)) // haut
        CATransaction.commit()
    }

    /// Image du masque, pour les tests (alpha au point donné, en coordonnées de la fenêtre).
    func maskAlpha(at point: CGPoint) -> UInt8 {
        var a: UInt8 = 0
        guard let ctx = CGContext(data: &a, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return 0 }
        ctx.translateBy(x: -point.x, y: -point.y)
        maskRoot.render(in: ctx)
        return a
    }
}

// MARK: - Ligne de réglage (titre + curseur)

final class SliderItem: NSView {
    private let label = NSTextField(labelWithString: "")
    private let slider: NSSlider
    private let title: String
    private let format: (Double) -> String
    private let onChange: (Double) -> Void

    init(title: String, min: Double, max: Double, value: Double,
         format: @escaping (Double) -> String, onChange: @escaping (Double) -> Void) {
        self.title = title
        self.format = format
        self.onChange = onChange
        slider = NSSlider(value: value, minValue: min, maxValue: max, target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 48))
        label.font = .systemFont(ofSize: 12)
        label.frame = NSRect(x: 16, y: 26, width: 210, height: 16)
        slider.frame = NSRect(x: 14, y: 4, width: 212, height: 20)
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(changed)
        addSubview(label)
        addSubview(slider)
        updateLabel()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func updateLabel() { label.stringValue = "\(title) : \(format(slider.doubleValue))" }
    @objc private func changed() { updateLabel(); onChange(slider.doubleValue) }
}

// MARK: - Raccourci clavier global ⌃⌥H (Carbon, aucune autorisation requise)

final class HotKey {
    private var ref: EventHotKeyRef?
    private static var action: (() -> Void)?

    init(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        HotKey.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.action?() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x48414C4F), id: 1) // "HALO"
        RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref)
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var windows: [OverlayWindow] = []
    /// Écoute des mouvements de souris : rien ne tourne quand la souris est immobile.
    private var monitors: [Any] = []
    private var toggleItem: NSMenuItem!
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        buildMenu()
        buildWindows()

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        hotKey = HotKey(keyCode: kVK_ANSI_H, modifiers: controlKey | optionKey) { [weak self] in self?.toggle() }

        setEnabled(Settings.shared.enabled)
    }

    private func buildMenu() {
        let menu = NSMenu()

        toggleItem = NSMenuItem(title: "Activé", action: #selector(toggle), keyEquivalent: "h")
        toggleItem.keyEquivalentModifierMask = [.control, .option]
        toggleItem.target = self
        menu.addItem(toggleItem)

        let settingsItem = NSMenuItem(title: "Réglages…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quitter Halo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    // MARK: Fenêtre Réglages
    // Les curseurs sont dans une vraie fenêtre : dans un menu, ils se bloquaient
    // quand la souris sortait du menu pendant un glissement.

    private var settingsWindow: NSPanel?

    @objc private func showSettings() {
        if settingsWindow == nil { settingsWindow = makeSettingsWindow() }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func makeSettingsWindow() -> NSPanel {
        let s = Settings.shared
        let px: (Double) -> String = { "\(Int($0)) pt" }
        let rows: [NSView] = [
            SliderItem(title: "Rayon clair", min: 40, max: 800, value: Double(s.radius), format: px) { [weak self] v in
                Settings.shared.radius = CGFloat(v); self?.refresh()
            },
            SliderItem(title: "Fondu", min: 0, max: 600, value: Double(s.fade), format: px) { [weak self] v in
                Settings.shared.fade = CGFloat(v); self?.refresh()
            },
            SliderItem(title: "Assombrissement", min: 0, max: 0.95, value: Double(s.darkness),
                       format: { "\(Int($0 * 100)) %" }) { [weak self] v in
                Settings.shared.darkness = CGFloat(v); self?.refresh()
            },
        ]

        let rowH: CGFloat = 48
        let size = NSSize(width: 240, height: rowH * CGFloat(rows.count) + 16)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.titled, .closable, .utilityWindow],
                            backing: .buffered, defer: false)
        panel.title = "Halo"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        // Au-dessus du voile, pour rester toujours net.
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        for (i, row) in rows.enumerated() {
            row.frame.origin = CGPoint(x: 0, y: size.height - 8 - rowH * CGFloat(i + 1))
            content.addSubview(row)
        }
        panel.contentView = content
        panel.center()
        return panel
    }

    private func buildWindows() {
        let old = windows
        windows = NSScreen.screens.map { OverlayWindow(screen: $0) }
        tick()
        // Les nouvelles fenêtres s'affichent avant de retirer les anciennes : pas de trou.
        if Settings.shared.enabled { windows.forEach { $0.orderFrontRegardless() } }
        old.forEach { $0.orderOut(nil) }
    }

    @objc private func screensChanged() { buildWindows() }

    private func refresh() { windows.forEach { $0.applySettings() }; tick() }

    private func tick() {
        let m = NSEvent.mouseLocation
        windows.forEach { $0.follow(mouse: m) }
    }

    private func startMonitoring() {
        guard monitors.isEmpty else { return }
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        // Mouvements dans les autres apps...
        if let g = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in self?.tick() }) {
            monitors.append(g)
        }
        // ... et dans les fenêtres de Halo (Réglages, menu).
        if let l = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] e in self?.tick(); return e }) {
            monitors.append(l)
        }
    }

    private func stopMonitoring() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
    }

    @objc private func toggle() { setEnabled(!Settings.shared.enabled) }

    private func setEnabled(_ on: Bool) {
        Settings.shared.enabled = on
        toggleItem.state = on ? .on : .off
        windows.forEach { on ? $0.orderFrontRegardless() : $0.orderOut(nil) }
        on ? startMonitoring() : stopMonitoring()
        tick()
        statusItem.button?.image = NSImage(systemSymbolName: on ? "circle.dashed.inset.filled" : "circle.dashed",
                                           accessibilityDescription: "Halo")
    }
}

// Autotest du masque : Halo --selftest (0 = clair, 255 = sombre).
if CommandLine.arguments.contains("--selftest") {
    _ = NSApplication.shared
    let s = Settings.shared
    let w = OverlayWindow(screen: NSScreen.screens[0])
    let f = NSScreen.screens[0].frame
    let c = CGPoint(x: f.midX.rounded(), y: f.midY.rounded())
    w.follow(mouse: c)
    let local = CGPoint(x: c.x - f.minX, y: c.y - f.minY)
    let checks: [(String, CGPoint, ClosedRange<Int>)] = [
        ("centre", local, 0...0),
        ("bord zone nette", CGPoint(x: local.x + s.radius - 2, y: local.y), 0...5),
        ("milieu du fondu", CGPoint(x: local.x + s.radius + s.fade / 2, y: local.y), 60...200),
        ("fin du fondu", CGPoint(x: local.x + s.radius + s.fade + 1, y: local.y), 250...255),
        ("coin du carré du cercle", CGPoint(x: local.x + s.radius + s.fade - 3, y: local.y + s.radius + s.fade - 3), 250...255),
        ("gauche", CGPoint(x: 5, y: local.y), 255...255),
        ("haut", CGPoint(x: local.x, y: f.height - 5), 255...255),
        ("bas", CGPoint(x: local.x, y: 5), 255...255),
        ("coin écran", CGPoint(x: f.width - 3, y: 3), 255...255),
    ]
    var ok = true
    for (name, p, range) in checks {
        let a = Int(w.maskAlpha(at: p))
        let pass = range.contains(a)
        ok = ok && pass
        print("\(pass ? "OK " : "ERR") \(name): \(a)")
    }
    exit(ok ? 0 : 1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // pas d'icône dans le Dock
app.run()
