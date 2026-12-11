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
    private struct Binding {
        let id: UInt32
        let ref: EventHotKeyRef
        let shortcut: Shortcut
    }
    // nil identifies the launcher; file URLs identify favorite applications.
    private var bindings: [URL?: Binding] = [:]
    private let favoritesKey = "favoriteApplications"
    private(set) var favorites: [Favorite] = []
    private lazy var editor = FavoritesWindow(controller:self)
    var openFavorite: (URL) -> Void = { _ in }
    private var installed = false
    private var serial: UInt32 = 0
    var current: Shortcut? { bindings[nil]?.shortcut }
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
        let result = InstallEventHandler(GetApplicationEventTarget(), { _,event,_ in
            guard let launcher = NSApp.delegate as? Launcher, !launcher.shortcuts.recording else { return noErr }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x464C434B else { return OSStatus(eventNotHandledErr) }
            launcher.shortcuts.dispatch(id.id) { launcher.toggle() }
            return noErr
        },1,&spec,nil,nil)
        guard result == noErr else { change.target = nil; return }
        installed = true
        menu.addItem(withTitle:"Favorites…",action:#selector(showFavorites),keyEquivalent:"").target = self
        if let data = defaults.data(forKey:favoritesKey) {
            favorites = (try? JSONDecoder().decode([Favorite].self,from:data)) ?? []
        }
        for item in favorites { _ = register(item.shortcut, for:item.url) }
        let preferred = saved ?? .standard
        for candidate in [preferred, .standard, .fallback] {
            if apply(candidate, persist:false) { break }
        }
        if current != preferred {
            change.title = "Change Shortcut… (\(preferred.label) unavailable)"
        }
    }

    @objc private func showFavorites() { editor.show() }

    func dispatch(_ id: UInt32, toggle: () -> Void) {
        guard let match = bindings.first(where: { $0.value.id == id }) else { return }
        if let url = match.key { openFavorite(url) } else { toggle() }
    }

    func activeID(for url: URL?) -> UInt32? { bindings[url]?.id }

    private func register(_ shortcut: Shortcut, for url: URL?) -> Bool {
        guard installed else { return false }
        for (target, binding) in bindings where binding.shortcut.code == shortcut.code &&
            binding.shortcut.modifiers == shortcut.modifiers { return target == url }
        guard !shortcut.reserved else { return false }
        serial &+= 1
        var next: EventHotKeyRef?
        let id = EventHotKeyID(signature:0x464C434B,id:serial)
        guard RegisterEventHotKey(shortcut.code,shortcut.modifiers,id,GetApplicationEventTarget(),
                                  UInt32(kEventHotKeyExclusive),&next) == noErr, let next else { return false }
        if let old = bindings[url], UnregisterEventHotKey(old.ref) != noErr {
            UnregisterEventHotKey(next)
            return false
        }
        bindings[url] = Binding(id:serial,ref:next,shortcut:shortcut)
        return true
    }

    func assign(_ shortcut: Shortcut, to url: URL) -> Bool {
        guard register(shortcut,for:url) else { return false }
        if let i = favorites.firstIndex(where: { $0.url == url }) {
            favorites[i].shortcut = shortcut
        } else {
            favorites.append(Favorite(url:url,shortcut:shortcut))
        }
        saveFavorites()
        return true
    }

    func remove(_ url: URL) {
        if let binding = bindings[url], UnregisterEventHotKey(binding.ref) != noErr { NSSound.beep(); return }
        bindings[url] = nil
        favorites.removeAll { $0.url == url }
        saveFavorites()
    }

    private func saveFavorites() {
        defaults.set(try? JSONEncoder().encode(favorites),forKey:favoritesKey)
    }

    func apply(_ shortcut: Shortcut, persist: Bool) -> Bool {
        guard register(shortcut,for:nil) else { return false }
        if persist {
            defaults.set(try? JSONEncoder().encode(shortcut),forKey:preference)
        }
        show.title = "Show MK Launcher   " + shortcut.label
        status?.button?.toolTip = show.title
        return true
    }

    @objc private func edit(_ sender: NSMenuItem) {
        record(for:nil) { sender.title = "Change Shortcut…" }
    }

    func record(for url: URL?, saved: () -> Void) {
        guard !recording else { return }
        recording = true
        defer { recording = false }
        NSApp.activate(ignoringOtherApps:true)
        let alert = NSAlert()
        alert.messageText = url.map { "Shortcut for " + $0.deletingPathExtension().lastPathComponent } ?? "Launcher shortcut"
        alert.informativeText = "Press a combination with ⌘, ⌥ or ⌃, or a function key. Esc cancels."
        let save = alert.addButton(withTitle:"Save")
        alert.addButton(withTitle:"Cancel")
        if url == nil { alert.addButton(withTitle:"Use ⌥Space") }
        let box = NSView(frame:NSRect(x:0,y:0,width:340,height:72))
        let label = NSTextField(labelWithString:bindings[url]?.shortcut.label ?? "Press shortcut")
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
            let success = url.map { assign(candidate,to:$0) } ?? apply(candidate,persist:true)
            if success { saved(); return }
            label.stringValue = candidate.label
            hint.stringValue = "Unavailable. Your shortcut hasn’t changed."
            save.isEnabled = false
        }
    }
}
