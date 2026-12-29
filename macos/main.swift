import AppKit
import ApplicationServices
import Carbon
import ServiceManagement

private let hotkeySignature: OSType = 0x52545447

final class ColoredLoginSwitch: NSButton {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setButtonType(.toggle)
        isBordered = false
        title = ""
        focusRingType = .none
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func draw(_ dirtyRect: NSRect) {
        let track = bounds.insetBy(dx: 0, dy: 1)
        let trackPath = NSBezierPath(roundedRect: track, xRadius: track.height / 2, yRadius: track.height / 2)
        let trackColor = state == .on
            ? NSColor(srgbRed: 0.03, green: 0.47, blue: 0.97, alpha: 1)
            : NSColor(srgbRed: 0.86, green: 0.86, blue: 0.87, alpha: 1)
        trackColor.setFill()
        trackPath.fill()

        let knobSize = track.height - 6
        let knobX = state == .on ? track.maxX - knobSize - 3 : track.minX + 3
        let knob = NSRect(x: knobX, y: track.minY + 3, width: knobSize, height: knobSize)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: knob).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}

private func hotkeyPressed(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return noErr }

    var identifier = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &identifier
    )
    guard status == noErr else {
        NSLog("hotkey callback received an event without an ID")
        return noErr
    }

    NSLog("hotkey callback fired: id=%u", identifier.id)
    Unmanaged<RettangoloDelegate>.fromOpaque(userData)
        .takeUnretainedValue()
        .applyMode(identifier.id)
    return noErr
}

final class RettangoloDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private var hotkeys: [EventHotKeyRef] = []
    private var shortcutStatus = "Keyboard shortcuts"
    private var loginSwitch: ColoredLoginSwitch?
    private var menuBuilt = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        if #available(macOS 13.0, *) {
            DispatchQueue.global(qos: .utility).async {
                Self.removeLegacyLoginAgent()
            }
        }

        registerHotkeys()
        installMenuBarItem()
    }

    private func installMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "▣"
        item.button?.toolTip = "rettangolo window manager"

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    private func buildMenu(_ menu: NSMenu) {
        menu.addItem(NSMenuItem(title: shortcutStatus, action: nil, keyEquivalent: ""))
        menu.addItem(.separator())

        let leftHalfItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        leftHalfItem.attributedTitle = halfTitle(fillsLeft: true, shortcut: "^⌥←")
        leftHalfItem.isEnabled = false
        menu.addItem(leftHalfItem)

        let rightHalfItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        rightHalfItem.attributedTitle = halfTitle(fillsLeft: false, shortcut: "^⌥→")
        rightHalfItem.isEnabled = false
        menu.addItem(rightHalfItem)

        let topHalfItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        topHalfItem.attributedTitle = halfTitle(fillsLeft: true, shortcut: "^⌥↑", fillsTop: true)
        topHalfItem.isEnabled = false
        menu.addItem(topHalfItem)

        let bottomHalfItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        bottomHalfItem.attributedTitle = halfTitle(fillsLeft: true, shortcut: "^⌥↓", fillsTop: true, fillsBottom: true)
        bottomHalfItem.isEnabled = false
        menu.addItem(bottomHalfItem)

        let maximizeItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        maximizeItem.attributedTitle = fullTitle(shortcut: "^⌥⏎")
        maximizeItem.isEnabled = false
        menu.addItem(maximizeItem)

        menu.addItem(.separator())
        let loginMenuItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        let loginRow = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 38))
        let loginLabel = NSTextField(labelWithString: "Open rettangolo at login")
        let loginToggle = ColoredLoginSwitch(frame: .zero)
        loginToggle.target = self
        loginToggle.action = #selector(toggleLoginItem(_:))
        loginToggle.setAccessibilityLabel("Open rettangolo at login")
        loginLabel.translatesAutoresizingMaskIntoConstraints = false
        loginToggle.translatesAutoresizingMaskIntoConstraints = false
        loginRow.addSubview(loginLabel)
        loginRow.addSubview(loginToggle)
        NSLayoutConstraint.activate([
            loginLabel.leadingAnchor.constraint(equalTo: loginRow.leadingAnchor, constant: 12),
            loginLabel.centerYAnchor.constraint(equalTo: loginRow.centerYAnchor),
            loginToggle.leadingAnchor.constraint(greaterThanOrEqualTo: loginLabel.trailingAnchor, constant: 12),
            loginToggle.trailingAnchor.constraint(equalTo: loginRow.trailingAnchor, constant: -12),
            loginToggle.centerYAnchor.constraint(equalTo: loginRow.centerYAnchor),
            loginToggle.widthAnchor.constraint(equalToConstant: 66),
            loginToggle.heightAnchor.constraint(equalToConstant: 32)
        ])
        loginMenuItem.view = loginRow
        loginSwitch = loginToggle
        menu.addItem(loginMenuItem)
        updateLoginItem()

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit rettangolo", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        menuBuilt = true
    }

    private func halfTitle(
        fillsLeft: Bool,
        shortcut: String,
        fillsTop: Bool = false,
        fillsBottom: Bool = false
    ) -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.image = halfIcon(fillsLeft: fillsLeft, fillsTop: fillsTop, fillsBottom: fillsBottom)
        attachment.bounds = NSRect(x: 0, y: -2, width: 20, height: 14)
        let title = NSMutableAttributedString(attachment: attachment)
        title.append(NSAttributedString(string: "   \(shortcut)"))
        return title
    }

    private func fullTitle(shortcut: String) -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.image = fullIcon()
        attachment.bounds = NSRect(x: 0, y: -2, width: 20, height: 14)
        let title = NSMutableAttributedString(attachment: attachment)
        title.append(NSAttributedString(string: "   \(shortcut)"))
        return title
    }

    private func fullIcon() -> NSImage {
        let size = NSSize(width: 20, height: 14)
        let image = NSImage(size: size)
        image.lockFocus()

        let bounds = NSRect(x: 0.75, y: 0.75, width: 18.5, height: 12.5)
        let outline = NSBezierPath(roundedRect: bounds, xRadius: 2, yRadius: 2)
        NSColor(calibratedWhite: 0.16, alpha: 0.95).setStroke()
        outline.lineWidth = 1.5
        outline.stroke()

        let fill = NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: 16, height: 10), xRadius: 1, yRadius: 1)
        NSColor(calibratedWhite: 0.48, alpha: 1).setFill()
        fill.fill()

        image.unlockFocus()
        image.isTemplate = false
        return image
    }

    private func halfIcon(
        fillsLeft: Bool,
        fillsTop: Bool = false,
        fillsBottom: Bool = false
    ) -> NSImage {
        let size = NSSize(width: 20, height: 14)
        let image = NSImage(size: size)
        image.lockFocus()

        let bounds = NSRect(x: 0.75, y: 0.75, width: 18.5, height: 12.5)
        let outer = NSBezierPath(roundedRect: bounds, xRadius: 2, yRadius: 2)
        NSColor(calibratedWhite: 0.16, alpha: 0.95).setStroke()
        outer.lineWidth = 1.5
        outer.stroke()

        let fillRect = fillsTop
            ? NSRect(x: 2, y: fillsBottom ? 2 : 7.1, width: 16, height: 4.9)
            : NSRect(x: fillsLeft ? 2 : 10.9, y: 2, width: 7.1, height: 10)
        let filledHalf = NSBezierPath(roundedRect: fillRect, xRadius: 1, yRadius: 1)
        NSColor(calibratedWhite: 0.48, alpha: 1).setFill()
        filledHalf.fill()

        let divider = NSBezierPath()
        if fillsTop {
            divider.move(to: NSPoint(x: 1.5, y: 6.9))
            divider.line(to: NSPoint(x: 18.5, y: 6.9))
        } else {
            divider.move(to: NSPoint(x: 9.9, y: 1.5))
            divider.line(to: NSPoint(x: 9.9, y: 12.5))
        }
        NSColor(calibratedWhite: 0.16, alpha: 0.95).setStroke()
        divider.lineWidth = 1.25
        divider.stroke()

        image.unlockFocus()
        image.isTemplate = false
        return image
    }

    private func registerHotkeys() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            hotkeyPressed,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            nil
        )

        guard handlerStatus == noErr else {
            shortcutStatus = "Hotkey registration failed: event handler (\(handlerStatus))"
            NSLog("%@", shortcutStatus)
            return
        }

        let keyCodes: [UInt32] = [123, 124, 126, 125, 36]
        let names = ["Left", "Right", "Up", "Down", "Return"]
        var failures: [String] = []
        for (index, keyCode) in keyCodes.enumerated() {
            let identifier = EventHotKeyID(signature: hotkeySignature, id: UInt32(index + 1))
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(
                keyCode,
                UInt32(controlKey | optionKey),
                identifier,
                GetApplicationEventTarget(),
                0,
                &reference
            )
            if status == noErr, let reference {
                hotkeys.append(reference)
            } else {
                failures.append("\(names[index]) (\(status))")
            }
        }

        shortcutStatus = failures.isEmpty
            ? "Keyboard shortcuts"
            : "Hotkey registration failed: \(failures.joined(separator: ", "))"
        NSLog("%@", shortcutStatus)
    }

    fileprivate func applyMode(_ mode: UInt32) {
        guard let frontmost = NSWorkspace.shared.frontmostApplication,
              let bundleIdentifier = frontmost.bundleIdentifier else {
            NSLog("hotkey %u: could not identify the frontmost app", mode)
            return
        }
        guard frontmost.processIdentifier != NSRunningApplication.current.processIdentifier else {
            NSLog("hotkey %u: rettangolo is frontmost; focus a window in the app you want to move", mode)
            return
        }

        if #available(macOS 27.3, *) {
            let globalTrusted = AXIsProcessTrusted()
            let options = [
                kAXTrustedCheckOptionTargetBundleIdentifier as String: bundleIdentifier,
                kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
            ] as CFDictionary
            let targetTrusted = AXIsProcessTrustedWithOptions(options)
            NSLog(
                "hotkey %u: trust status for %@ (%@): global=%@ target=%@",
                mode,
                frontmost.localizedName ?? "unknown app",
                bundleIdentifier,
                globalTrusted ? "yes" : "no",
                targetTrusted ? "yes" : "no"
            )
            if !targetTrusted {
                NSLog("hotkey %u: trying the Accessibility request directly", mode)
            }
        } else if !AXIsProcessTrusted() {
            NSLog("hotkey %u: Accessibility permission is not active for rettangolo", mode)
            requestAccessibilityIfNeeded()
            return
        }

        let app = AXUIElementCreateApplication(frontmost.processIdentifier)
        var focusedValue: CFTypeRef?
        let focusedError = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &focusedValue)
        guard focusedError == .success, let focusedValue else {
            NSLog(
                "hotkey %u: focused window lookup for %@ failed (AXError %d)",
                mode,
                frontmost.localizedName ?? "unknown app",
                focusedError.rawValue
            )
            return
        }

        let window = focusedValue as! AXUIElement
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        let positionError = AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionValue)
        let sizeError = AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeValue)
        guard positionError == .success, sizeError == .success,
              let positionValue, let sizeValue else {
            NSLog(
                "hotkey %u: could not read %@ window frame (position AXError %d, size AXError %d)",
                mode,
                frontmost.localizedName ?? "unknown app",
                positionError.rawValue,
                sizeError.rawValue
            )
            return
        }

        var origin = CGPoint.zero
        var dimensions = CGSize.zero
        let validPosition = AXValueGetValue(positionValue as! AXValue, .cgPoint, &origin)
        let validSize = AXValueGetValue(sizeValue as! AXValue, .cgSize, &dimensions)
        guard validPosition, validSize else {
            NSLog("hotkey %u: focused window frame has an unexpected AXValue type", mode)
            return
        }

        guard let mainScreen = NSScreen.screens.first else {
            NSLog("hotkey %u: could not find a screen for focused window", mode)
            return
        }
        let mainTop = mainScreen.frame.size.height + mainScreen.frame.origin.y
        let center = CGPoint(
            x: origin.x + dimensions.width / 2,
            y: mainTop - origin.y - dimensions.height / 2
        )
        guard let screen = NSScreen.screens.first(where: { NSPointInRect(center, $0.frame) }) ?? NSScreen.main else {
            NSLog("hotkey %u: could not find a screen for focused window", mode)
            return
        }

        let visible = screen.visibleFrame
        let screenY = mainTop - visible.maxY
        let halfWidth = visible.size.width / 2
        let halfHeight = visible.size.height / 2
        let targetOrigin: CGPoint
        let targetSize: CGSize
        switch mode {
        case 1:
            targetOrigin = CGPoint(x: visible.origin.x, y: screenY)
            targetSize = CGSize(width: halfWidth, height: visible.size.height)
        case 2:
            targetOrigin = CGPoint(x: visible.origin.x + halfWidth, y: screenY)
            targetSize = CGSize(width: visible.size.width - halfWidth, height: visible.size.height)
        case 3:
            targetOrigin = CGPoint(x: visible.origin.x, y: screenY)
            targetSize = CGSize(width: visible.size.width, height: halfHeight)
        case 4:
            targetOrigin = CGPoint(x: visible.origin.x, y: screenY + halfHeight)
            targetSize = CGSize(width: visible.size.width, height: visible.size.height - halfHeight)
        default:
            targetOrigin = CGPoint(x: visible.origin.x, y: screenY)
            targetSize = visible.size
        }

        var mutableTargetOrigin = targetOrigin
        var mutableTargetSize = targetSize
        guard let targetPosition = AXValueCreate(.cgPoint, &mutableTargetOrigin),
              let targetDimensions = AXValueCreate(.cgSize, &mutableTargetSize) else {
            NSLog("hotkey %u: could not create target window frame values", mode)
            return
        }

        // Avoid overwriting a frame or focus change that happened while the target was calculated.
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == frontmost.processIdentifier else {
            NSLog("hotkey %u: frontmost app changed before the window frame could be applied", mode)
            return
        }
        var currentFocusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &currentFocusedValue) == .success,
              let currentFocusedValue,
              CFEqual(currentFocusedValue, focusedValue) else {
            NSLog("hotkey %u: focused window changed before the window frame could be applied", mode)
            return
        }
        var currentPositionValue: CFTypeRef?
        var currentSizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &currentPositionValue) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &currentSizeValue) == .success,
              let currentPositionValue, let currentSizeValue else {
            NSLog("hotkey %u: could not recheck the focused window frame before applying it", mode)
            return
        }
        var currentOrigin = CGPoint.zero
        var currentDimensions = CGSize.zero
        guard AXValueGetValue(currentPositionValue as! AXValue, .cgPoint, &currentOrigin),
              AXValueGetValue(currentSizeValue as! AXValue, .cgSize, &currentDimensions),
              currentOrigin == origin, currentDimensions == dimensions else {
            NSLog("hotkey %u: window frame changed before the target frame could be applied", mode)
            return
        }

        // Accessibility exposes position and size as separate writes; report either partial failure.
        let moveError = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, targetPosition)
        let resizeError = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, targetDimensions)
        NSLog(
            "hotkey %u: %@ target frame %@; move AXError %d, resize AXError %d",
            mode,
            frontmost.localizedName ?? "unknown app",
            NSStringFromRect(NSRect(origin: targetOrigin, size: targetSize)),
            moveError.rawValue,
            resizeError.rawValue
        )
    }

    private func requestAccessibilityIfNeeded() {
        if #available(macOS 27.3, *) { return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private func updateLoginItem() {
        if #available(macOS 13.0, *) {
            let status = SMAppService.mainApp.status
            loginSwitch?.state = (status == .enabled || status == .requiresApproval) ? .on : .off
            if status == .requiresApproval {
                loginSwitch?.toolTip = "Open at Login is waiting for approval in System Settings"
                loginSwitch?.setAccessibilityLabel("Open rettangolo at login, approval required")
            } else {
                loginSwitch?.toolTip = nil
                loginSwitch?.setAccessibilityLabel("Open rettangolo at login")
            }
            return
        }

        let path = (NSHomeDirectory() as NSString)
            .appendingPathComponent("Library/LaunchAgents/dev.rettangolo.app.plist")
        loginSwitch?.state = FileManager.default.fileExists(atPath: path) ? .on : .off
        loginSwitch?.toolTip = nil
        loginSwitch?.setAccessibilityLabel("Open rettangolo at login")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if !menuBuilt {
            buildMenu(menu)
        }
        updateLoginItem()
    }

    @objc private func toggleLoginItem(_ sender: NSSwitch) {
        if #available(macOS 13.0, *) {
            let service = SMAppService.mainApp
            do {
                if sender.state == .on {
                    try service.register()
                } else {
                    try service.unregister()
                }
            } catch {
                NSLog("rettangolo could not update Open at Login: %@", error.localizedDescription)
                let alert = NSAlert(error: error)
                alert.runModal()
            }

            updateLoginItem()
            if service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
            return
        }

        let directory = (NSHomeDirectory() as NSString).appendingPathComponent("Library/LaunchAgents")
        let path = (directory as NSString).appendingPathComponent("dev.rettangolo.app.plist")
        if sender.state == .on {
            do {
                try FileManager.default.createDirectory(
                    atPath: directory,
                    withIntermediateDirectories: true
                )
                let agent: [String: Any] = [
                    "Label": "dev.rettangolo.app",
                    "ProgramArguments": [Bundle.main.executableURL?.path ?? ""],
                    "RunAtLoad": true,
                    "KeepAlive": false
                ]
                let data = try PropertyListSerialization.data(fromPropertyList: agent, format: .xml, options: 0)
                try data.write(to: URL(fileURLWithPath: path), options: .atomic)
            } catch {
                NSLog("rettangolo could not enable Open at Login: %@", error.localizedDescription)
            }
        } else {
            do {
                try FileManager.default.removeItem(atPath: path)
            } catch {
                NSLog("rettangolo could not disable Open at Login: %@", error.localizedDescription)
            }
        }
        updateLoginItem()
    }

    private static func removeLegacyLoginAgent() {
        let path = (NSHomeDirectory() as NSString)
            .appendingPathComponent("Library/LaunchAgents/dev.rettangolo.app.plist")
        do {
            if FileManager.default.fileExists(atPath: path) {
                try FileManager.default.removeItem(atPath: path)
            }
        } catch {
            NSLog("rettangolo could not remove its legacy login agent: %@", error.localizedDescription)
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

let application = NSApplication.shared
let delegate = RettangoloDelegate()
application.delegate = delegate
application.run()
