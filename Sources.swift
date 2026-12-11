import CoreServices
import Foundation
// Apple no longer supports this legacy API. Keep failures isolated to Favorites.
func favorites() -> [URL] {
    guard let list = LSSharedFileListCreate(nil, kLSSharedFileListFavoriteItems.takeUnretainedValue(), nil)?.takeRetainedValue(),
          let snapshot = LSSharedFileListCopySnapshot(list, nil)?.takeRetainedValue() as? [LSSharedFileListItem] else { return [] }
    let flags = UInt32(kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes)
    return snapshot.compactMap { item in
        guard let value = LSSharedFileListItemCopyResolvedURL(item, flags, nil)?.takeRetainedValue() else { return nil }
        let url = value as URL
        guard url.isFileURL, let info = try? url.resourceValues(forKeys:[.isDirectoryKey,.isPackageKey]),
              info.isDirectory == true, info.isPackage != true else { return nil }
        return url
    }
}

private let paneNames = [
    "Lock-Screen-Settings.extension":"Lock Screen", "Keyboard-Settings.extension":"Keyboard",
    "ControlCenter-Settings.extension":"Menu Bar", "Transfer-Reset-Settings.extension":"Transfer or Reset",
    "Accessibility-Settings.extension":"Accessibility", "Internet-Accounts-Settings.extension":"Internet Accounts",
    "Touch-ID-Settings.extension":"Touch ID & Password", "Software-Update-Settings.extension":"Software Update",
    "Spotlight-Settings.extension":"Spotlight", "Time-Machine-Settings.extension":"Time Machine",
    "Date-Time-Settings.extension":"Date & Time", "Mouse-Settings.extension":"Mouse",
    "wifi-settings-extension":"Wi-Fi", "Family-Settings.extension":"Family",
    "Appearance-Settings.extension":"Appearance", "AirDrop-Handoff-Settings.extension":"AirDrop & Handoff",
    "Battery-Settings.extension":"Battery", "NetworkExtensionSettingsUI.NESettingsUIExtension":"VPN",
    "Sound-Settings.extension":"Sound", "Screen-Time-Settings.extension":"Screen Time",
    "SecurityImprovements-Settings.extension":"Background Security Improvements",
    "Localization-Settings.extension":"Language & Region", "Game-Controller-Settings.extension":"Game Controllers",
    "Startup-Disk-Settings.extension":"Startup Disk", "settings.Storage":"Storage",
    "Print-Scan-Settings.extension":"Printers & Scanners", "LoginItems-Settings.extension":"Login Items & Extensions",
    "Network-Settings.extension":"Network", "Focus-Settings.extension":"Focus",
    "settings.PrivacySecurity.extension":"Privacy & Security", "SystemProfiler.AboutExtension":"About",
    "Game-Center-Settings.extension":"Game Center", "Profiles-Settings.extension":"Device Management",
    "Coverage-Settings.extension":"AppleCare & Warranty", "Desktop-Settings.extension":"Desktop & Dock",
    "BluetoothSettings":"Bluetooth", "systempreferences.AppleIDSettings":"Apple Account",
    "Trackpad-Settings.extension":"Trackpad", "WalletSettingsExtension":"Wallet & Apple Pay",
    "systempreferences.GeneralSettings":"General", "Displays-Settings.extension":"Displays",
    "Wallpaper-Settings.extension":"Wallpaper", "Sharing-Settings.extension":"Sharing",
    "Users-Groups-Settings.extension":"Users & Groups", "Notifications-Settings.extension":"Notifications",
    "Siri-Settings.extension":"Apple Intelligence & Siri"
]

func settings() -> [Entry] {
    let root = URL(fileURLWithPath:"/System/Library/ExtensionKit/Extensions")
    let urls = (try? FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)) ?? []
    var entries = [Entry]()
    for url in urls.sorted(by: { $0.path < $1.path }) {
        guard let bundle = Bundle(url:url), let id = bundle.bundleIdentifier,
              id.hasPrefix("com.apple."), let pane = paneNames[String(id.dropFirst(10))],
              let attributes = bundle.infoDictionary?["EXAppExtensionAttributes"] as? [String:Any],
              let meta = attributes["SettingsExtensionAttributes"] as? [String:Any],
              meta["allowsXAppleSystemPreferencesURLScheme"] as? Bool == true,
              let base = URL(string:"x-apple.systempreferences:" + id) else { continue }
        entries.append(Entry(base,pane,kind:.setting(pane)))
        if id == "com.apple.Keyboard-Settings.extension" {
            for (name,anchor) in [("Keyboard Shortcuts","Shortcuts"),("Modifier Keys","ModifierKeys")] {
                if let target = URL(string:base.absoluteString + "?" + anchor) {
                    entries.append(Entry(target,name,kind:.setting(pane)))
                }
            }
        }
        guard let file = meta["searchTermsFileName"] as? String,
              let path = bundle.url(forResource:file,withExtension:"searchTerms"),
              let data = try? Data(contentsOf:path),
              let groups = try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any] else { continue }
        var seen: Set<String> = [pane.lowercased()]
        if pane == "Keyboard" { seen.formUnion(["keyboard shortcuts","modifier keys"]) }
        for anchor in groups.keys.sorted() {
            guard let group = groups[anchor] as? [String:Any],
                  let rows = group["localizableStrings"] as? [[String:Any]],
                  let token = anchor.addingPercentEncoding(withAllowedCharacters:.alphanumerics),
                  let target = URL(string:base.absoluteString + "?" + token) else { continue }
            for row in rows {
                guard let name = row["title"] as? String, !name.isEmpty, !name.contains("%@"),
                      seen.insert(name.lowercased()).inserted else { continue }
                let keywords = (row["index"] as? String ?? "").split(separator:",").map {
                    Entry.normalize($0.trimmingCharacters(in:.whitespaces))
                }
                entries.append(Entry(target,name,kind:.setting(pane),keywords:keywords))
            }
        }
    }
    return entries
}
