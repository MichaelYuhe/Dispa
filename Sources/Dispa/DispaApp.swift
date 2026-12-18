import SwiftUI
import AppKit
import DisplayAlignCore

@main
struct DispaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandMenu("Alignment") {
                    Button("Show Alignment Window") { delegate.showPanel() }
                        .keyboardShortcut("a", modifiers: [.command, .shift])
                }
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = AppViewModel()
    private var item: NSStatusItem?
    private let statusMenu = NSMenu()
    private lazy var panel: NSWindow = {
        let window = NSWindow(contentViewController: NSHostingController(rootView: ContentView(model: model)))
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = "Dispa"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.center()
        return window
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusMenu.delegate = self
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item?.button {
            button.image = NSImage(systemSymbolName: "scope", accessibilityDescription: "Dispa")
            button.image?.isTemplate = true
            button.toolTip = "Dispa"
        }
        item?.menu = statusMenu
        model.refresh(autoApplyIfReconnected: false)
        showPanel()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        model.refresh(autoApplyIfReconnected: false)
        model.refreshLaunchAtLoginStatus()
        menu.removeAllItems()

        let openItem = NSMenuItem(title: "Open Dispa...", action: #selector(showPanel), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let alignItem = NSMenuItem(title: "Align Displays", action: #selector(startAlignment), keyEquivalent: "a")
        alignItem.keyEquivalentModifierMask = [.command, .shift]
        alignItem.target = self
        alignItem.isEnabled = model.memory != nil && model.edgeCalibration == nil
        menu.addItem(alignItem)

        let savedSlots = LayoutMemory.slots.filter { model.memory?.layouts[$0] != nil }
        if !savedSlots.isEmpty {
            menu.addItem(.separator())
            let header = NSMenuItem(title: "Saved Layouts", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for edge in savedSlots {
                let presetItem = NSMenuItem(
                    title: edge.referencePositionLabel(referenceName: model.referenceShortName),
                    action: #selector(applyPresetFromMenu(_:)),
                    keyEquivalent: ""
                )
                presetItem.target = self
                presetItem.representedObject = edge.rawValue
                if let saved = model.memory?.layouts[edge], model.current == saved {
                    presetItem.state = .on
                }
                menu.addItem(presetItem)
            }
        }

        menu.addItem(.separator())

        let autoApplyItem = NSMenuItem(
            title: "Auto-Apply on Reconnect",
            action: #selector(toggleAutoApply),
            keyEquivalent: ""
        )
        autoApplyItem.target = self
        autoApplyItem.state = model.autoApplyOnReconnect ? .on : .off
        menu.addItem(autoApplyItem)

        let loginItem = NSMenuItem(
            title: "Launch at Login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        loginItem.target = self
        loginItem.state = model.launchAtLogin ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Dispa", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)
    }

    @objc func showPanel() {
        model.refresh(autoApplyIfReconnected: false)
        guard model.edgeCalibration == nil else { return }
        NSApp.activate(ignoringOtherApps: true)
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }),
           !screen.visibleFrame.contains(panel.frame) {
            let area = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2,
                                         y: area.midY - panel.frame.height / 2))
        }
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func startAlignment() {
        model.refresh(autoApplyIfReconnected: false)
        model.start()
    }

    @objc private func applyPresetFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let edge = RelativeEdge(rawValue: raw) else { return }
        model.restore(edge)
    }

    @objc private func toggleAutoApply() {
        model.autoApplyOnReconnect.toggle()
    }

    @objc private func toggleLaunchAtLogin() {
        model.setLaunchAtLogin(!model.launchAtLogin)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        model.refresh(autoApplyIfReconnected: true)
    }

    func applicationDidResignActive(_ notification: Notification) { model.cancelOverlayAndRestore() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
