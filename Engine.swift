import AppKit
import CoreServices

struct Entry {
    enum Kind { case app, folder, setting(String) }
    let kind: Kind
    let keywords: [[UInt8]]
    let url: URL
    let name: String
    let key: [UInt8]
    static func normalize(_ s: String) -> [UInt8] {
        Array(s.folding(options: [.caseInsensitive,.diacriticInsensitive,.widthInsensitive], locale: .current).utf8)
    }
    init(_ url: URL, _ title: String? = nil, kind: Kind = .app, keywords: [[UInt8]] = []) {
        self.kind = kind
        self.keywords = keywords
        self.url = url
        name = title ?? url.deletingPathExtension().lastPathComponent
        key = Self.normalize(name)
    }
    private func contains(_ query: [UInt8]) -> Bool {
        guard !query.isEmpty, key.count >= query.count else { return false }
        for start in 0...(key.count - query.count) where key[start] == query[0] {
            if key[start...].starts(with:query) { return true }
        }
        return false
    }
    func score(_ query: [UInt8]) -> Int {
        guard !query.isEmpty else { return 0 }
        if case .setting(let pane) = kind {
            if key == query { return pane == name ? 98000 : 96000 }
            if key.starts(with: query) { return (pane == name ? 48000 : 40000) - key.count }
            guard query.count >= 3 else { return 0 }
            if keywords.contains(query) { return 37000 - key.count }
            if contains(query) { return 30000 - key.count }
            return 0
        }
        if case .folder = kind {
            if key == query { return 99000 }
            if key.starts(with:query) { return 49000 - key.count }
            return query.count >= 3 && contains(query) ? 31000 - key.count : 0
        }
        if key == query { return 100000 }
        if key.starts(with: query) { return 50000 - key.count }
        var i = 0, points = 10000 - key.count, last = -2
        for (j,c) in key.enumerated() where c == query[i] {
            if j == 0 || key[j-1] == 32 || key[j-1] == 45 { points += 100 }
            if last + 1 == j { points += 60 }
            points -= j
            i += 1
            if i == query.count { return points }
            last = j
        }
        return 0
    }
}

func discover() -> [Entry] {
    let fm = FileManager.default
    let paths = ["/Applications","/System/Applications","/System/Library/CoreServices/Applications",
                 fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
    var urls = Set<URL>()
    for path in paths {
        guard let files = fm.enumerator(at: URL(fileURLWithPath:path), includingPropertiesForKeys:[.isPackageKey],
                                        options:[.skipsPackageDescendants,.skipsHiddenFiles]) else { continue }
        for case let url as URL in files where url.pathExtension.lowercased() == "app" {
            files.skipDescendants()
            urls.insert(url)
        }
    }
    urls.insert(URL(fileURLWithPath:"/System/Library/CoreServices/Finder.app"))
    return urls.map { Entry($0) }.sorted { $0.url.path < $1.url.path }
}

func matches(_ entries: [Entry], _ text: String, _ preferred: String? = nil) -> [Entry] {
    let q = Entry.normalize(text)
    guard !q.isEmpty else { return [] }
    var best: [(Entry,Int)] = []
    for e in entries {
        var score = e.score(q)
        guard score > 0 else { continue }
        if case .app = e.kind, preferred != nil && preferred == e.url.path { score += 40000 }
        let i = best.firstIndex { $0.1 < score } ?? best.count
        if i < 5 {
            best.insert((e,score),at:i)
            if best.count > 5 { best.removeLast() }
        }
    }
    return best.map { $0.0 }
}

func definition(_ word: String) -> String? {
    DCSCopyTextDefinition(nil,word as CFString,CFRange(location:0,length:word.utf16.count))?.takeRetainedValue() as String?
}

// Bounded expression parser. Percent is postfix; exponentiation associates right.
struct Math {
    enum Invalid: Error { case expression }
    var chars: [Character]
    var i = 0
    mutating func eat(_ c: Character) -> Bool {
        while i < chars.count && chars[i].isWhitespace { i += 1 }
        guard i < chars.count && chars[i] == c else { return false }
        i += 1
        return true
    }
    mutating func expr(_ min: Int = 0) throws -> Double {
        var x: Double
        if eat("-") { x = try -expr(3) }
        else if eat("+") { x = try expr(3) }
        else if eat("(") {
            x = try expr()
            guard eat(")") else { throw Invalid.expression }
        } else {
            let start = i
            while i < chars.count && (chars[i].isNumber || chars[i] == ".") { i += 1 }
            guard let n = Double(String(chars[start..<i])) else { throw Invalid.expression }
            x = n
        }
        while true {
            if eat("%") { x /= 100 }
            else if min <= 3 && eat("^") { x = try pow(x,expr(3)) }
            else if min <= 2 && eat("*") { x *= try expr(3) }
            else if min <= 2 && eat("/") { x /= try expr(3) }
            else if min <= 1 && eat("+") { x += try expr(2) }
            else if min <= 1 && eat("-") { x -= try expr(2) }
            else { return x }
        }
    }
    static func evaluate(_ s: String) -> String? {
        guard s.utf8.count <= 180, s.contains(where: { "+-*/^%÷×−".contains($0) }) else { return nil }
        var parser = Math(chars:Array(s.replacingOccurrences(of:"×",with:"*").replacingOccurrences(of:"÷",with:"/").replacingOccurrences(of:"−",with:"-")))
        guard let value = try? parser.expr(), parser.i == parser.chars.count, value.isFinite else { return nil }
        return String(format:"%.14g", value)
    }
}
