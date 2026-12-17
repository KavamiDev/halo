// Halo : floute tout l'écran sauf une zone autour de la souris.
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
    /// Largeur du dégradé entre net et flou (points).
    var fade: CGFloat {
        get { CGFloat(value("fade", 200)) }
        set { d.set(Double(newValue), forKey: "fade") }
    }
    /// Assombrissement de la zone floue (0 à 1).
    var darkness: CGFloat {
        get { CGFloat(value("darkness", 0.3)) }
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
    private let blurView = NSVisualEffectView()
    private let dimView = NSView()
    /// Masque : transparent au centre (net), opaque autour (flou).
    private let mask = CAGradientLayer()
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

        blurView.frame = bounds
        blurView.autoresizingMask = [.width, .height]
        blurView.blendingMode = .behindWindow
        blurView.material = .fullScreenUI
        blurView.state = .active
        container.addSubview(blurView)

        dimView.frame = bounds
        dimView.autoresizingMask = [.width, .height]
        dimView.wantsLayer = true
        container.addSubview(dimView)

        mask.type = .radial
        mask.startPoint = CGPoint(x: 0.5, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 1)
        container.layer?.mask = mask

        applySettings()
    }

    /// Recalcule le dégradé après un changement de réglage.
    func applySettings() {
        let s = Settings.shared
        let size = targetScreen.frame.size
        // Le masque doit couvrir tout l'écran quelle que soit la position de la souris.
        let side = 2 * hypot(size.width, size.height) + 2 * (s.radius + s.fade)
        let half = side / 2
        let inner = min(s.radius / half, 0.999)
        let outer = min((s.radius + s.fade) / half, 1)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        // Plusieurs étapes pour un fondu doux (courbe en S plutôt que linéaire).
        var colors: [CGColor] = [NSColor.clear.cgColor]
        var locations: [NSNumber] = [0, NSNumber(value: Double(inner))]
        colors.append(NSColor.clear.cgColor)
        let steps = 8
        for i in 1...steps {
            let t = Double(i) / Double(steps)
            let eased = t * t * (3 - 2 * t) // smoothstep
            colors.append(NSColor.black.withAlphaComponent(eased).cgColor)
            locations.append(NSNumber(value: Double(inner) + (Double(outer) - Double(inner)) * t))
        }
        colors.append(NSColor.black.cgColor)
        locations.append(1)
        mask.colors = colors
        mask.locations = locations
        dimView.layer?.backgroundColor = NSColor.black.withAlphaComponent(s.darkness).cgColor
        CATransaction.commit()
    }

    /// Place le centre net sur la souris (coordonnées globales).
    func follow(mouse global: NSPoint) {
        let p = CGPoint(x: global.x - targetScreen.frame.minX, y: global.y - targetScreen.frame.minY)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.position = p
        CATransaction.commit()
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
    private var timer: Timer?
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

        // Suit la souris à ~60 i/s, même quand le menu est ouvert.
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t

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
            SliderItem(title: "Rayon net", min: 40, max: 800, value: Double(s.radius), format: px) { [weak self] v in
                Settings.shared.radius = CGFloat(v); self?.refresh()
            },
            SliderItem(title: "Fondu", min: 0, max: 600, value: Double(s.fade), format: px) { [weak self] v in
                Settings.shared.fade = CGFloat(v); self?.refresh()
            },
            SliderItem(title: "Assombrissement", min: 0, max: 0.9, value: Double(s.darkness),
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
        windows.forEach { $0.orderOut(nil) }
        windows = NSScreen.screens.map { OverlayWindow(screen: $0) }
        if Settings.shared.enabled { windows.forEach { $0.orderFrontRegardless() } }
        tick()
    }

    @objc private func screensChanged() { buildWindows() }

    private func refresh() { windows.forEach { $0.applySettings() }; tick() }

    private func tick() {
        let m = NSEvent.mouseLocation
        windows.forEach { $0.follow(mouse: m) }
    }

    @objc private func toggle() { setEnabled(!Settings.shared.enabled) }

    private func setEnabled(_ on: Bool) {
        Settings.shared.enabled = on
        toggleItem.state = on ? .on : .off
        windows.forEach { on ? $0.orderFrontRegardless() : $0.orderOut(nil) }
        statusItem.button?.image = NSImage(systemSymbolName: on ? "circle.dashed.inset.filled" : "circle.dashed",
                                           accessibilityDescription: "Halo")
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // pas d'icône dans le Dock
app.run()
