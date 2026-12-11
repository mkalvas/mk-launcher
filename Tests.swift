import Foundation

@main struct Tests {
    static func main() {
        for (expr, expected) in ["2+3*4":"14", " (2 + 3) × 4 ":"20", "5/2":"2.5", "-2^2":"-4",
                                  "2^3^2":"512","250*15%":"37.5","2^-3":"0.125","0.1+.2":"0.3"] {
            precondition(Math.evaluate(expr) == expected, expr)
        }
        for expr in ["2+","(3+2","1/0","2+2)","1 2+4","3..4+5","slack",""] {
            precondition(Math.evaluate(expr) == nil,expr)
        }
        let fixtures = ["Slack Beta","Slack","Firefox","Zed","System Settings","Résumé"].map {
            Entry(URL(fileURLWithPath:"/Applications/"+$0+".app"))
        }
        for (q,target) in ["slack":"Slack","zed":"Zed","ffx":"Firefox","sset":"System Settings","resume":"Résumé"] {
            precondition(matches(fixtures,q).first?.name == target)
        }
        precondition(matches(fixtures,"sl",fixtures[0].url.path).first?.name == "Slack Beta")
        precondition(matches(fixtures,"slack",fixtures[0].url.path).first?.name == "Slack")
        let panes = settings()
        let folders = favorites().map { Entry($0,$0.lastPathComponent,kind:.folder) }
        let apps = discover() + folders + panes
        for q in ["keyboard shortcuts","bluetooth","wi-fi","modifier keys","displays","software update","sound","privacy","login items","wallpaper","trackpad","keyboard","network"] {
            print(q, matches(apps,q).first?.name ?? "missing")
        }
        let setting = Entry(URL(string:"x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!, "Slack",kind:.setting("Slack"))
        let folder = Entry(URL(fileURLWithPath:"/tmp/Slack"),"Slack",kind:.folder)
        precondition(matches([folder,setting]+fixtures,"slack").first?.url == fixtures[1].url)
        precondition(matches([setting,folder],"slack").first?.url == folder.url)
        precondition(matches(panes,"keyboard shortcuts").first?.url.query == "Shortcuts")
        precondition(matches(panes,"modifier keys").first?.url.query == "ModifierKeys")
        precondition(matches(panes,"bluetooth").first?.name == "Bluetooth")
        let samples = ["keyboard shortcuts","privacy","login","bluetooth","s","sl","sla","slac","slack","z","ze","zed","f","fi","fir","fire","firefox","ffx","1+2","example"]
        var times = [Double]()
        var count = 0
        for i in 0..<10000 {
            let q = samples[i%samples.count]
            let start = DispatchTime.now().uptimeNanoseconds
            count += Math.evaluate(q) == nil ? matches(apps,q).count : 1
            times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1000)
        }
        times.sort()
        print("Entries",apps.count,"results",count,"µs p50/p95/p99",times[5000],times[9500],times[9900])
        for q in ["slack","zed","firefox"] { print(q, matches(apps,q).first?.name ?? "missing") }
        print("Dictionary preview:",definition("apple")?.prefix(45) ?? "unavailable")
    }
}
