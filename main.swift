import AppKit
import Carbon.HIToolbox

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    var handle: ((NSEvent)->Bool)?
    var dragHeader: ((NSEvent)->Void)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, let dragHeader {
            let point = event.locationInWindow
            let depth = frame.height - point.y
            if depth < 60 && (depth < 15 || depth > 51 || point.x < 19 || point.x > frame.width-52) {
                dragHeader(event)
                return
            }
        }
        if event.type == .keyDown && (fieldEditor(false, for:nil) as? NSTextView)?.hasMarkedText() != true && handle?(event) == true { return }
        super.sendEvent(event)
    }
}

enum Result {
    case item(Entry), dictionary(String), number(String), web(String)
}

final class Launcher: NSObject, NSApplicationDelegate, NSTextFieldDelegate, NSWindowDelegate {
    let panel = Panel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    let input = NSTextField()
    let grip = DragGrip()
    var displayBounds = NSRect.zero
    let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    var shortcuts: ShortcutController!
    var catalog = [Entry]()
    var panes = [Entry]()
    var folders = [Entry]()
    var entries = [Entry]()
    var searchable = [Entry]()
    var results = [Result]()
    var history = UserDefaults.standard.dictionary(forKey:"choices") as? [String:String] ?? [:]
    var testAction: ((Result) -> Void)?
    var selected = 0
    var query = ""
    var preview = ""
    var anchor = NSPoint.zero
    var rows = [(NSButton, NSImageView, NSTextField, NSTextField)]()
    let dictionaryQueue = DispatchQueue(label:"MK Launcher.Dictionary")
    var pending: DispatchWorkItem?
    var icons = [URL:NSImage]()
    var recent = [Entry]()
    let width: CGFloat = 580
    let height: CGFloat = 54

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        let view = NSVisualEffectView()
        view.material = .popover
        view.state = .active
        // Clip the WindowServer backdrop as well as the foreground layer.
        let mask = NSImage(size:NSSize(width:38,height:38),flipped:false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect:rect,xRadius:18,yRadius:18).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top:18,left:18,bottom:18,right:18)
        mask.resizingMode = .stretch
        view.maskImage = mask
        view.wantsLayer = true
        view.layer?.cornerRadius = 18
        view.layer?.masksToBounds = true
        panel.contentView = view
        input.placeholderString = "Search"
        input.font = .systemFont(ofSize:23)
        input.isBordered = false
        input.drawsBackground = false
        input.focusRingType = .none
        input.delegate = self
        view.addSubview(input)
        grip.image = NSImage(systemSymbolName:"arrow.up.and.down.and.arrow.left.and.right",accessibilityDescription:"Move launcher")
        grip.contentTintColor = .secondaryLabelColor
        grip.toolTip = "Drag to move"
        panel.dragHeader = { [weak self] in self?.drag($0) }
        view.addSubview(grip)
        for index in 0..<7 {
            let button = NSButton(title:"",target:self,action:#selector(clicked(_:)))
            button.isBordered = false
            button.tag = index
            button.wantsLayer = true
            button.layer?.cornerRadius = 10
            let icon = NSImageView(frame:NSRect(x:12,y:10,width:32,height:32))
            icon.imageScaling = .scaleProportionallyUpOrDown
            let title = NSTextField(labelWithString:"")
            title.font = .systemFont(ofSize:16,weight:.medium)
            title.frame = NSRect(x:55,y:20,width:420,height:24)
            let detail = NSTextField(labelWithString:"")
            detail.font = .systemFont(ofSize:12)
            detail.frame = NSRect(x:55,y:5,width:484,height:17)
            for label in [title,detail] { label.lineBreakMode = .byTruncatingTail; label.maximumNumberOfLines = 1 }
            for item in [icon,title,detail] { button.addSubview(item) }
            view.addSubview(button)
            rows.append((button,icon,title,detail))
        }
        let glyph = NSImage(size:NSSize(width:18,height:18),flipped:false) { _ in
            NSColor.black.set()
            let prompt = NSBezierPath()
            prompt.lineWidth = 2.5
            prompt.lineCapStyle = .round
            prompt.lineJoinStyle = .round
            prompt.move(to:NSPoint(x:2,y:14))
            prompt.line(to:NSPoint(x:7,y:9))
            prompt.line(to:NSPoint(x:2,y:4))
            prompt.stroke()
            NSBezierPath(roundedRect:NSRect(x:9,y:3,width:8,height:2.5),xRadius:0.6,yRadius:0.6).fill()
            return true
        }
        glyph.isTemplate = true
        glyph.accessibilityDescription = "MK Launcher"
        status.button?.image = glyph
        let menu = NSMenu()
        let show = menu.addItem(withTitle:"Show MK Launcher",action:#selector(toggle),keyEquivalent:"")
        show.target = self
        let testing = CommandLine.arguments.contains("--smoke-test")
        let suite = "dev.mkalvas.mk-launcher.test." + UUID().uuidString
        let preferences = testing ? UserDefaults(suiteName:suite)! : .standard
        shortcuts = ShortcutController(show:show,status:status,defaults:preferences)
        shortcuts.openFavorite = { [weak self] url in
            if self?.panel.isVisible == true { self?.close() }
            self?.openApplication(url)
        }
        shortcuts.start(menu:menu)
        menu.addItem(.separator())
        menu.addItem(withTitle:"Quit MK Launcher",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        status.menu = menu
        panel.handle = { [weak self] event in self?.key(event) ?? false }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self,selector:#selector(active(_:)),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        if testing {
            precondition(input.placeholderString == "Search")
            let testKey = Shortcut(code:UInt32(kVK_F18),modifiers:UInt32(controlKey | optionKey | shiftKey),key:"F18")
            precondition(shortcuts.apply(testKey,persist:true))
            precondition(shortcuts.saved == testKey)
            let replacement = Shortcut(code:UInt32(kVK_F19),modifiers:testKey.modifiers,key:"F19")
            precondition(shortcuts.apply(replacement,persist:true))
            precondition(shortcuts.saved == replacement)
            let spotlight = Shortcut(code:UInt32(kVK_Space),modifiers:UInt32(cmdKey),key:"Space")
            print("⌘Space reserved:",spotlight.reserved)
            if spotlight.reserved {
                precondition(!shortcuts.apply(spotlight,persist:true))
                precondition(shortcuts.current == replacement && shortcuts.saved == replacement)
            }
            func record(_ key: Int, _ flags: NSEvent.ModifierFlags, confirm: Bool) {
                let timer = Timer(timeInterval:0.12,repeats:false) { _ in
                    guard let window = NSApp.modalWindow else { fatalError("Missing recorder") }
                    for (code,mods) in [(key,flags),(confirm ? kVK_Return : kVK_Escape,NSEvent.ModifierFlags())] {
                        let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:mods,
                            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                            context:nil,characters:" ",charactersIgnoringModifiers:" ",isARepeat:false,keyCode:UInt16(code))!
                        NSApp.postEvent(event,atStart:false)
                    }
                }
                RunLoop.main.add(timer,forMode:.modalPanel)
                menu.performActionForItem(at:1)
            }
            record(kVK_F18,[.control,.option,.shift],confirm:false)
            precondition(shortcuts.saved == replacement)
            record(kVK_F18,[.control,.option,.shift],confirm:true)
            precondition(shortcuts.saved == testKey)
            let first = URL(fileURLWithPath:"/Applications/Firefox.app")
            let second = URL(fileURLWithPath:"/Applications/Slack.app")
            precondition(!shortcuts.assign(testKey,to:first))
            precondition(shortcuts.assign(replacement,to:first))
            precondition(!shortcuts.assign(replacement,to:second))
            precondition(!shortcuts.apply(replacement,persist:true))
            let third = Shortcut(code:UInt32(kVK_F17),modifiers:testKey.modifiers,key:"F17")
            precondition(shortcuts.assign(third,to:second))
            precondition(!shortcuts.assign(third,to:first))
            let stored = preferences.data(forKey:"favoriteApplications")!
            let decoded = try! JSONDecoder().decode([Favorite].self,from:stored)
            precondition(decoded == shortcuts.favorites && decoded.count == 2)
            var launched: [URL] = []
            shortcuts.openFavorite = { launched.append($0) }
            func sendHotKey(_ serial: UInt32) {
                var id = EventHotKeyID(signature:0x464C434B,id:serial)
                var event: EventRef?
                precondition(CreateEvent(nil,OSType(kEventClassKeyboard),UInt32(kEventHotKeyPressed),
                                         GetCurrentEventTime(),0,&event) == noErr)
                defer { ReleaseEvent(event) }
                precondition(SetEventParameter(event,EventParamName(kEventParamDirectObject),
                             EventParamType(typeEventHotKeyID),MemoryLayout<EventHotKeyID>.size,&id) == noErr)
                precondition(SendEventToEventTarget(event,GetApplicationEventTarget()) == noErr)
            }
            let stale = shortcuts.activeID(for:first)!
            sendHotKey(stale)
            sendHotKey(shortcuts.activeID(for:second)!)
            let window = FavoritesWindow(controller:shortcuts)
            window.show()
            window.dismiss()
            shortcuts.remove(second)
            precondition(shortcuts.assign(third,to:first))
            sendHotKey(stale)
            sendHotKey(shortcuts.activeID(for:first)!)
            precondition(launched == [first,second,first])
            shortcuts.remove(first)
            precondition(shortcuts.favorites.isEmpty && shortcuts.saved == testKey)
            print("Favorites tests passed")
            preferences.removePersistentDomain(forName:suite)
            print("Shortcut:",show.title)
            DispatchQueue.main.async { self.smokeTest() }
            return
        }
        DispatchQueue.global(qos:.utility).async {
            let items = settings()
            DispatchQueue.main.async {
                self.panes = items
                if self.panel.isVisible && self.query.first == ">" { self.update(force:true) }
            }
        }
        refresh()
        Timer.scheduledTimer(withTimeInterval:120,repeats:true) { [weak self] _ in self?.refresh() }
    }
    // Drive the panel itself, intercepting actions before they affect other apps.
    func smokeTest() {
        catalog = discover()
        panes = settings()
        folders = favorites().map { Entry($0,$0.lastPathComponent,kind:.folder) }
        print("Settings",panes.count,"Favorites",folders.count)
        guard let mask = (panel.contentView as? NSVisualEffectView)?.maskImage,
              let data = mask.tiffRepresentation, let pixels = NSBitmapImageRep(data:data) else {
            fatalError("Missing backdrop mask")
        }
        precondition(pixels.colorAt(x:0,y:0)?.alphaComponent == 0)
        precondition(pixels.colorAt(x:pixels.pixelsWide/2,y:pixels.pixelsHigh/2)?.alphaComponent == 1)
        precondition(NSWorkspace.shared.urlForApplication(toOpen:panes[0].url)?.lastPathComponent == "System Settings.app")
        catalog += ["Slack","Zed"].map { Entry(URL(fileURLWithPath:"/Applications/"+$0+".app")) }
        func press(_ code: Int) {
            panel.sendEvent(NSEvent.keyEvent(with:.keyDown, location:.zero, modifierFlags:[],
                timestamp:0, windowNumber:panel.windowNumber, context:nil, characters:"",
                charactersIgnoringModifiers:"", isARepeat:false, keyCode:UInt16(code))!)
        }
        var received: Result?
        testAction = { received = $0 }
        toggle()
        precondition(panel.isVisible && input.currentEditor() != nil)
        input.stringValue = "slack"
        update()
        input.stringValue = "zed"
        press(kVK_Return)
        guard case .item(let e) = received, e.name == "Zed" else { fatalError("Stale selection") }
        toggle()
        input.stringValue = "slack"
        update()
        press(kVK_UpArrow)
        press(kVK_UpArrow)
        press(kVK_Return)
        guard case .dictionary("slack") = received else { fatalError("Dictionary selection") }
        toggle()
        input.stringValue = "12 * 3"
        press(kVK_Return)
        guard case .number("36") = received else { fatalError("Math selection") }
        toggle()
        input.stringValue = "firefox"
        update()
        press(kVK_Escape)
        precondition(!panel.isVisible)
        toggle()
        input.stringValue = "?  mac & cheese"
        press(kVK_Return)
        guard case .web("mac & cheese") = received else { fatalError("Explicit search") }
        toggle()
        input.stringValue = "slack"
        update()
        press(kVK_UpArrow)
        press(kVK_Return)
        guard case .web("slack") = received else { fatalError("Web fallback") }
        toggle()
        input.stringValue = "?"
        update()
        precondition(results.isEmpty)
        input.stringValue = "> keyboard shortcuts"
        update()
        precondition(results.allSatisfy { if case .item(let entry) = $0, case .setting = entry.kind { return true }; return false })
        press(kVK_Return)
        guard case .item(let item) = received, case .setting("Keyboard") = item.kind else { fatalError("Keyboard shortcuts") }
        if let folder = folders.first {
            toggle()
            input.stringValue = folder.name
            update()
            guard let index = results.firstIndex(where: { if case .item(let e) = $0 { return e.url == folder.url }; return false }) else { fatalError("Missing favorite") }
            selected = index
            press(kVK_Return)
            guard case .item(let chosen) = received, case .folder = chosen.kind else { fatalError("Folder") }
        }
        let reference = NSRect(x:0,y:0,width:1800,height:1200)
        precondition(Placement.home(in:reference,width:width).y == 773)
        precondition(Placement.restoredY([0.5,2.0/3],in:reference) == 773)
        precondition(Placement.restoredY([0.5,0.5],in:reference) == 633)
        precondition(Placement.restoredY([0.5,2.0/3,0],in:reference) == 833)
        precondition(Placement.restoredY([0.5,0.62,1],in:reference) == 773)
        var snap = Placement()
        let home = Placement.home(in:displayBounds,width:width)
        let close = NSPoint(x:home.x+6,y:home.y-8)
        precondition(snap.snap(close,in:displayBounds,width:width) == home)
        let held = NSPoint(x:home.x+16,y:home.y-15)
        precondition(snap.snap(held,in:displayBounds,width:width) == home)
        let away = NSPoint(x:home.x+26,y:home.y-26)
        precondition(snap.snap(away,in:displayBounds,width:width) == away)
        let command = Firefox.command("fish & chips")
        print("Firefox command:",command?.executableURL?.path ?? "not installed")
        if let command { precondition(command.arguments == ["--search","fish & chips"]) }
        print("Panel tests passed")
        NSApp.terminate(nil)
    }
    @objc func active(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.activationPolicy == .regular, let url = app.bundleURL else { return }
        recent.removeAll { $0.url == url }
        recent.insert(Entry(url,app.localizedName),at:0)
        recent = Array(recent.prefix(12))
    }
    func refresh() {
        DispatchQueue.global(qos:.utility).async {
            let favoriteEntries = favorites().map { Entry($0,$0.lastPathComponent,kind:.folder) }
            DispatchQueue.main.async { self.folders = favoriteEntries }
        }
        DispatchQueue.global(qos:.utility).async {
            let apps = discover()
            DispatchQueue.main.async {
                self.catalog = apps
                if self.panel.isVisible && self.entries.isEmpty { self.entries = apps; self.searchable = apps + self.folders; self.update(force:true) }
            }
        }
    }
    @objc func toggle() {
        if panel.isVisible { close(); return }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!
        restore(screen)
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        var seen = Set<URL>()
        let live = running.compactMap { app in app.bundleURL.map { Entry($0,app.localizedName) } }
        entries = (recent.filter { e in live.contains { $0.url == e.url } } + live + catalog).filter { seen.insert($0.url).inserted }
        searchable = entries + folders
        input.stringValue = ""
        update(force:true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(input)
    }
    func close() { pending?.cancel(); panel.orderOut(nil) }
    func windowDidResignKey(_ notification: Notification) { if panel.isVisible { close() } }
    func controlTextDidChange(_ obj: Notification) { update() }
    func update(force: Bool = false) {
        let text = input.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard force || text != query else { return }
        pending?.cancel()
        query = text
        selected = 0
        preview = ""
        let term = text.dropFirst().trimmingCharacters(in:.whitespacesAndNewlines)
        if text.first == "?" {
            results = term.isEmpty ? [] : [.web(term)]
        } else if text.first == ">" {
            if term.isEmpty {
                results = panes.filter { entry in
                    guard case .setting(let pane) = entry.kind else { return false }
                    return entry.name == pane
                }.prefix(5).map(Result.item)
            } else {
                results = matches(panes,term).map(Result.item)
            }
        } else if text.isEmpty {
            results = entries.prefix(5).map(Result.item)
        } else if let number = Math.evaluate(text) {
            results = [.number(number)]
        } else {
            results = matches(searchable,text,history[text.lowercased()]).map(Result.item)
            if text.utf8.count <= 120 && text.contains(where: { $0.isLetter }) {
                results.append(.dictionary(text))
                let work = DispatchWorkItem {
                    let value = definition(text)?.replacingOccurrences(of:"\n",with:" ")
                    DispatchQueue.main.async {
                        guard self.query == text && self.panel.isVisible else { return }
                        self.preview = value ?? "Open in Dictionary"
                        self.draw()
                    }
                }
                pending = work
                dictionaryQueue.asyncAfter(deadline:.now()+0.045,execute:work)
            }
        }
        if !text.isEmpty && text.first != "?" && text.first != ">" {
            results.append(.web(text))
        }
        draw()
    }
    func draw() {
        let h = 72 + CGFloat(results.count)*height
        let top = Placement.clamp(anchor,to:displayBounds,size:NSSize(width:width,height:h))
        panel.setFrame(NSRect(x:top.x,y:top.y-h,width:width,height:h),display:false)
        grip.frame = NSRect(x:width-48,y:h-50,width:34,height:34)
        input.frame = NSRect(x:21,y:h-49,width:width-74,height:32)
        for (i,row) in rows.enumerated() {
            let (button,image,title,detail) = row
            button.isHidden = i >= results.count
            if button.isHidden { continue }
            button.frame = NSRect(x:9,y:h-62-CGFloat(i+1)*height,width:width-18,height:height-2)
            button.layer?.backgroundColor = (selected == i ? NSColor.controlAccentColor.withAlphaComponent(0.2) : NSColor.clear).cgColor
            detail.textColor = .secondaryLabelColor
            switch results[i] {
            case .item(let e):
                title.stringValue = e.name
                switch e.kind {
                case .setting(let pane):
                    image.image = NSImage(systemSymbolName:"gearshape",accessibilityDescription:nil)
                    detail.stringValue = e.name == pane ? "System Settings" : "System Settings  ›  " + pane
                    continue
                case .folder:
                    image.image = NSImage(systemSymbolName:"folder",accessibilityDescription:nil)
                    detail.stringValue = "Finder Favorites  ›  " + e.url.deletingLastPathComponent().path
                    continue
                case .app: break
                }
                image.image = icons[e.url] ?? NSImage(systemSymbolName:"app",accessibilityDescription:nil)
                if icons[e.url] == nil {
                    DispatchQueue.global(qos:.utility).async {
                        let icon = NSWorkspace.shared.icon(forFile:e.url.path)
                        DispatchQueue.main.async {
                            self.icons[e.url] = icon
                            if self.results.indices.contains(i), case .item(let current) = self.results[i], current.url == e.url { image.image = icon }
                        }
                    }
                }
                detail.stringValue = e.url.deletingLastPathComponent().path
            case .web(let term):
                image.image = NSImage(systemSymbolName:"globe",accessibilityDescription:nil)
                title.stringValue = "Search Firefox for “\(term)”"
                detail.stringValue = "Web search · Firefox default engine"
            case .dictionary(let word):
                image.image = NSImage(systemSymbolName:"book",accessibilityDescription:nil)
                title.stringValue = "Look up “\(word)”"
                detail.stringValue = preview.isEmpty ? "Dictionary" : preview
            case .number(let n):
                image.image = NSImage(systemSymbolName:"equal.circle",accessibilityDescription:nil)
                title.stringValue = n
                detail.stringValue = "Return to copy"
            }
        }
    }
    func key(_ event:NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_Escape: close()
        case kVK_Return,kVK_ANSI_KeypadEnter: update(); perform(reveal:event.modifierFlags.contains(.command))
        case kVK_UpArrow,kVK_DownArrow:
            if !results.isEmpty {
                selected = (selected + results.count + (Int(event.keyCode) == kVK_UpArrow ? -1 : 1)) % results.count
                draw()
            }
        default: return false
        }
        return true
    }
    @objc func clicked(_ sender:NSButton) { selected = sender.tag; perform(reveal:false) }
    func openApplication(_ url: URL) {
        NSWorkspace.shared.openApplication(at:url,configuration:.init()) { _,error in
            if let error { DispatchQueue.main.async { NSApp.presentError(error) } }
        }
    }

    func perform(reveal:Bool) {
        guard results.indices.contains(selected) else { NSSound.beep(); return }
        let result = results[selected]
        close()
        if let testAction { testAction(result); return }
        switch result {
        case .item(let entry):
            if case .setting = entry.kind {
                if !NSWorkspace.shared.open(entry.url) { NSSound.beep() }
                return
            }
            if reveal { NSWorkspace.shared.activateFileViewerSelecting([entry.url]); return }
            if case .folder = entry.kind {
                if !NSWorkspace.shared.open(entry.url) { NSSound.beep() }
                return
            }
            if !query.isEmpty {
                history[query.lowercased()] = entry.url.path
                UserDefaults.standard.set(history,forKey:"choices")
            }
            openApplication(entry.url)
        case .web(let term):
            Firefox.search(term)
        case .dictionary(let word):
            if let escaped = word.addingPercentEncoding(withAllowedCharacters:.alphanumerics),
               let url = URL(string:"dict://"+escaped) { NSWorkspace.shared.open(url) }
        case .number(let number):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(number,forType:.string)
        }
    }
}
let app = NSApplication.shared
let launcher = Launcher()
app.delegate = launcher
app.run()
