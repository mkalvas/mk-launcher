import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    let code: UInt32
    let modifiers: UInt32
    let key: String

    static let standard = Shortcut(code: UInt32(kVK_Space), modifiers: UInt32(optionKey), key: "Space")
    static let fallback = Shortcut(code: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey), key: "Space")
    static let flags: [(NSEvent.ModifierFlags, Int, String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"),
        (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")
    ]

    var label: String {
        Self.flags.map { modifiers & UInt32($0.1) != 0 ? $0.2 : "" }.joined() + key
    }

    static func recorded(_ event: NSEvent) -> Shortcut? {
        let mods = flags.reduce(UInt32(0)) { value, pair in
            event.modifierFlags.contains(pair.0) ? value | UInt32(pair.1) : value
        }
        let special = [kVK_Space:"Space", kVK_Return:"Return", kVK_Tab:"Tab",
                       kVK_Delete:"Delete", kVK_ForwardDelete:"⌦", kVK_LeftArrow:"←",
                       kVK_RightArrow:"→", kVK_UpArrow:"↑", kVK_DownArrow:"↓",
                       kVK_Home:"Home", kVK_End:"End", kVK_PageUp:"Page Up", kVK_PageDown:"Page Down"]
        let functions = [kVK_F1,kVK_F2,kVK_F3,kVK_F4,kVK_F5,kVK_F6,kVK_F7,kVK_F8,kVK_F9,kVK_F10,
                         kVK_F11,kVK_F12,kVK_F13,kVK_F14,kVK_F15,kVK_F16,kVK_F17,kVK_F18,kVK_F19,kVK_F20]
        let code = Int(event.keyCode)
        let name: String
        if let index = functions.firstIndex(of: code) {
            name = "F" + String(index + 1)
        } else {
            guard mods & UInt32(controlKey | optionKey | cmdKey) != 0, code != kVK_Escape else { return nil }
            guard let text = special[code] ?? event.characters(byApplyingModifiers: [])?.uppercased(),
                  !text.isEmpty, text.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
            name = text
        }
        return Shortcut(code: UInt32(code), modifiers: mods, key: name)
    }

    var reserved: Bool {
        var array: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&array) == noErr,
              let items = array?.takeRetainedValue() as? [[String: Any]] else { return false }
        return items.contains {
            $0["kHISymbolicHotKeyEnabled"] as? Bool == true &&
            $0["kHISymbolicHotKeyCode"] as? UInt32 == code &&
            $0["kHISymbolicHotKeyModifiers"] as? UInt32 == modifiers
        }
    }
}

final class ShortcutController: NSObject {
    private var registration: EventHotKeyRef?
    private var serial: UInt32 = 0
    private(set) var current: Shortcut?
    private var recording = false
    private let defaults: UserDefaults
    private let preference = "launcherShortcut"
    private let show: NSMenuItem
    private weak var status: NSStatusItem?

    init(show: NSMenuItem, status: NSStatusItem, defaults: UserDefaults = .standard) {
        self.show = show
        self.status = status
        self.defaults = defaults
        super.init()
    }

    var saved: Shortcut? {
        defaults.data(forKey: preference).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
    }

    func start(menu: NSMenu) {
        let change = menu.addItem(withTitle:"Change Shortcut…", action:#selector(edit), keyEquivalent:"")
        change.target = self
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _,_,_ in
            guard let launcher = NSApp.delegate as? Launcher, !launcher.shortcuts.recording else { return noErr }
            launcher.toggle()
            return noErr
        },1,&spec,nil,nil)
        guard installed == noErr else { change.isEnabled = false; return }
        let preferred = saved ?? .standard
        for candidate in [preferred, .standard, .fallback] {
            if apply(candidate, persist:false) { break }
        }
        if current != preferred {
            change.title = "Change Shortcut… (\(preferred.label) unavailable)"
        }
    }

    func apply(_ shortcut: Shortcut, persist: Bool) -> Bool {
        if current?.code != shortcut.code || current?.modifiers != shortcut.modifiers {
            guard !shortcut.reserved else { return false }
            serial &+= 1
            var next: EventHotKeyRef?
            let id = EventHotKeyID(signature:0x464C434B,id:serial)
            guard RegisterEventHotKey(shortcut.code,shortcut.modifiers,id,GetApplicationEventTarget(),
                                      UInt32(kEventHotKeyExclusive),&next) == noErr, let next else { return false }
            if let old = registration, UnregisterEventHotKey(old) != noErr {
                UnregisterEventHotKey(next)
                return false
            }
            registration = next
            current = shortcut
        }
        if persist {
            defaults.set(try? JSONEncoder().encode(shortcut),forKey:preference)
        }
        show.title = "Show MK Launcher   " + shortcut.label
        status?.button?.toolTip = show.title
        return true
    }

    @objc private func edit(_ sender: NSMenuItem) {
        guard !recording else { return }
        recording = true
        defer { recording = false }
        NSApp.activate(ignoringOtherApps:true)
        let alert = NSAlert()
        alert.messageText = "Launcher shortcut"
        alert.informativeText = "Press a combination with ⌘, ⌥ or ⌃, or a function key. Esc cancels."
        let save = alert.addButton(withTitle:"Save")
        alert.addButton(withTitle:"Cancel")
        alert.addButton(withTitle:"Use ⌥Space")
        let box = NSView(frame:NSRect(x:0,y:0,width:340,height:72))
        let label = NSTextField(labelWithString:current?.label ?? "Press shortcut")
        label.font = .systemFont(ofSize:24,weight:.medium)
        label.alignment = .center
        label.frame = NSRect(x:0,y:34,width:340,height:34)
        let hint = NSTextField(wrappingLabelWithString:"")
        hint.frame = NSRect(x:0,y:0,width:340,height:32)
        hint.alignment = .center
        hint.textColor = .secondaryLabelColor
        box.addSubview(label)
        box.addSubview(hint)
        alert.accessoryView = box
        var candidate: Shortcut?
        save.isEnabled = false
        let monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { event in
            guard event.window === alert.window else { return event }
            if event.keyCode == kVK_Escape { NSApp.abortModal(); return nil }
            if event.keyCode == kVK_Return && event.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty {
                if save.isEnabled { save.performClick(nil) }
                return nil
            }
            guard !event.isARepeat else { return nil }
            candidate = Shortcut.recorded(event)
            label.stringValue = candidate?.label ?? "Try another shortcut"
            save.isEnabled = candidate != nil && candidate?.reserved == false
            hint.stringValue = candidate == nil ? "Include ⌘, ⌥ or ⌃." :
                (save.isEnabled ? "Press Return to save." : "Already assigned in macOS Keyboard Shortcuts.")
            return nil
        }
        defer { if let monitor { NSEvent.removeMonitor(monitor) } }
        while true {
            let response = alert.runModal()
            if response == .alertThirdButtonReturn { candidate = .standard }
            else if response != .alertFirstButtonReturn { return }
            guard let candidate else { return }
            if apply(candidate,persist:true) { sender.title = "Change Shortcut…"; return }
            label.stringValue = candidate.label
            hint.stringValue = "Unavailable. Your shortcut hasn’t changed."
            save.isEnabled = false
        }
    }
}
