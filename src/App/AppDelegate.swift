import AppKit
import AVFoundation

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem!
    private let controller = Controller()
    private var lastDisplayed = ""

    private var remote: RemoteControl?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = item.button {
            let img = NSImage(systemSymbolName: "video.fill", accessibilityDescription: "HP 5MP HD")
            img?.isTemplate = true
            b.image = img
            b.toolTip = "HP 5MP HD virtual camera"
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        // Ask for camera permission once at launch so the prompt appears at install time, not mid-call.
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { _ in }
        }
        controller.start()
        remote = RemoteControl(controller: controller)
        remote?.start()
    }

    func applicationWillTerminate(_ notification: Notification) { controller.shutdown() }

    // The menu is rebuilt each time it opens, so no timers or UI updates run while it is closed.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let title = NSMenuItem(title: "HP 5MP HD", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        let st = NSMenuItem(title: controller.state, action: nil, keyEquivalent: "")
        st.isEnabled = false
        menu.addItem(st)
        let stats = NSMenuItem(title: "Frames sent \(controller.frameCount), dropped \(controller.droppedCount)", action: nil, keyEquivalent: "")
        stats.isEnabled = false
        menu.addItem(stats)
        menu.addItem(.separator())

        let sharp = NSMenuItem(title: "Sharpening", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        let cur = controller.settings.sharpness
        for (name, v) in [("Off", Float(0)), ("Low", Float(0.15)), ("Mild", Float(0.30)), ("Strong (default)", Float(0.60)), ("Extra", Float(1.20))] {
            let i = NSMenuItem(title: name, action: #selector(setSharp(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = v
            i.state = abs(cur - v) < 0.001 ? .on : .off
            sub.addItem(i)
        }
        sharp.submenu = sub
        menu.addItem(sharp)

        let nr = NSMenuItem(title: "Noise reduction", action: #selector(toggleNR), keyEquivalent: "")
        nr.target = self
        nr.state = controller.settings.noiseReduction ? .on : .off
        menu.addItem(nr)

        let lz = NSMenuItem(title: "Lanczos scaler (off = bilinear, lower power)", action: #selector(toggleLanczos), keyEquivalent: "")
        lz.target = self
        lz.state = controller.settings.lanczos ? .on : .off
        menu.addItem(lz)
        let bs = NSMenuItem(title: "Use bilinear scaler on battery", action: #selector(toggleBatterySaver), keyEquivalent: "")
        bs.target = self
        bs.state = controller.lowPowerOnBattery ? .on : .off
        menu.addItem(bs)

        let rend = NSMenuItem(title: "Renderer", action: nil, keyEquivalent: "")
        let rs = NSMenu()
        for r in [PipelineRenderer.gpu, .cpu] {
            let i = NSMenuItem(title: r == .gpu ? "GPU (Core Image)" : "CPU (software)", action: #selector(setRend(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = r.rawValue
            i.state = controller.rendererName == r.rawValue ? .on : .off
            rs.addItem(i)
        }
        rend.submenu = rs
        menu.addItem(rend)
        menu.addItem(.separator())
        let q = NSMenuItem(title: "Quit HP 5MP HD", action: #selector(quit), keyEquivalent: "q")
        q.target = self
        menu.addItem(q)
    }

    @objc private func setSharp(_ s: NSMenuItem) {
        guard let v = s.representedObject as? Float else { return }
        controller.update { $0.sharpness = v }
    }
    @objc private func toggleLanczos() { controller.update { $0.lanczos.toggle() } }
    @objc private func toggleBatterySaver() { controller.lowPowerOnBattery.toggle() }
    @objc private func toggleNR() { controller.update { $0.noiseReduction.toggle() } }
    @objc private func setRend(_ s: NSMenuItem) {
        guard let r = (s.representedObject as? String).flatMap(PipelineRenderer.init(rawValue:)) else { return }
        controller.setRenderer(r)
    }
    @objc private func quit() { NSApp.terminate(nil) }
}
