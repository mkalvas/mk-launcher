import AppKit
import UniformTypeIdentifiers

struct Favorite: Codable, Equatable {
    let url: URL
    var shortcut: Shortcut
}

private final class ListView: NSView {
    override var isFlipped: Bool { true }
}

final class FavoritesWindow: NSObject {
    private unowned let controller: ShortcutController
    private let window = NSWindow(contentRect:NSRect(x:0,y:0,width:490,height:380),
                                  styleMask:[.titled,.closable],backing:.buffered,defer:false)
    private let list = ListView()
    private let scroll = NSScrollView(frame:NSRect(x:18,y:65,width:454,height:258))

    init(controller: ShortcutController) {
        self.controller = controller
        super.init()
        window.title = "Favorites"
        window.isReleasedWhenClosed = false
        window.center()
        let content = window.contentView!
        let intro = NSTextField(wrappingLabelWithString:"Open or switch to an app from anywhere. Global shortcuts override shortcuts inside apps.")
        intro.frame = NSRect(x:22,y:330,width:446,height:38)
        content.addSubview(intro)
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.documentView = list
        content.addSubview(scroll)
        let add = NSButton(title:"Add Application…",target:self,action:#selector(addApp))
        add.frame = NSRect(x:12,y:16,width:164,height:32)
        content.addSubview(add)
        let done = NSButton(title:"Done",target:window,action:#selector(NSWindow.performClose(_:)))
        done.frame = NSRect(x:385,y:16,width:92,height:32)
        done.keyEquivalent = "\r"
        content.addSubview(done)
    }

    func show() {
        reload()
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
    }

    func dismiss() { window.close() }

    private func reload() {
        list.subviews.forEach { $0.removeFromSuperview() }
        let items = controller.favorites
        list.frame = NSRect(x:0,y:0,width:scroll.contentSize.width,
                            height:max(scroll.contentSize.height,CGFloat(items.count)*52))
        if items.isEmpty {
            let empty = NSTextField(labelWithString:"Add an application to assign its shortcut.")
            empty.textColor = .secondaryLabelColor
            empty.alignment = .center
            empty.frame = NSRect(x:0,y:115,width:list.bounds.width,height:22)
            list.addSubview(empty)
        }
        for (index,item) in items.enumerated() {
            let y = CGFloat(index)*52
            let icon = NSImageView(frame:NSRect(x:12,y:y+10,width:32,height:32))
            icon.image = NSWorkspace.shared.icon(forFile:item.url.path)
            icon.imageScaling = .scaleProportionallyUpOrDown
            list.addSubview(icon)
            let name = item.url.deletingPathExtension().lastPathComponent
            let label = NSTextField(labelWithString:name)
            label.font = .systemFont(ofSize:14,weight:.medium)
            label.lineBreakMode = .byTruncatingTail
            label.toolTip = item.url.path
            let unavailable = controller.activeID(for:item.url) == nil
            label.frame = NSRect(x:55,y:y+(unavailable ? 6 : 16),width:184,height:20)
            list.addSubview(label)
            if unavailable {
                let warning = NSTextField(labelWithString:"Shortcut unavailable")
                warning.font = .systemFont(ofSize:11)
                warning.textColor = .systemOrange
                warning.frame = NSRect(x:55,y:y+27,width:184,height:17)
                list.addSubview(warning)
            }
            let edit = NSButton(title:item.shortcut.label,target:self,action:#selector(editApp(_:)))
            edit.frame = NSRect(x:240,y:y+10,width:148,height:32)
            edit.tag = index
            edit.toolTip = "Change shortcut for " + name
            list.addSubview(edit)
            let remove = NSButton(image:NSImage(systemSymbolName:"minus.circle",accessibilityDescription:"Remove " + name)!,
                                  target:self,action:#selector(removeApp(_:)))
            remove.isBordered = false
            remove.frame = NSRect(x:392,y:y+12,width:30,height:28)
            remove.tag = index
            remove.toolTip = "Remove " + name
            list.addSubview(remove)
        }
    }

    @objc private func addApp() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.applicationBundle]
        picker.directoryURL = URL(fileURLWithPath:"/Applications")
        picker.prompt = "Choose"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        controller.record(for:url) {
            self.reload()
            self.list.scrollToVisible(NSRect(x:0,y:self.list.bounds.maxY-52,width:1,height:52))
        }
    }

    @objc private func editApp(_ sender:NSButton) {
        controller.record(for:controller.favorites[sender.tag].url) { self.reload() }
    }

    @objc private func removeApp(_ sender:NSButton) {
        controller.remove(controller.favorites[sender.tag].url)
        reload()
    }
}
