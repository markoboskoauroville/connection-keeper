// BYPASS ON THE STRIPE (request 114, Marko 29.11.2026: "you need to put bypass button at the top as action button. When there
// is a bypass, this application doesn't do anything with connection, but I can keep my connection speed running in the menu
// bar so I can see Internet monitoring basically only"). Request 109 (v96) had it beside the grip, as "no tick".
//
// The word stands in the top row beside FRANKFURT and CROATIA, in a fixed slot ("BYPASS ON" amber / "BYPASS OFF" grey, the
// slot as wide as the wider one, so nothing moves when it changes); the drop-down has the same switch.
// ON:  Bypass.write first (every gate closes, Shared/Bypass.swift), then the clean-up OFF does, without quitting: the tunnel's
//      flag removed, macOS's proxy off, the aggregation server and the keeper booted out and disabled (so not loaded at login),
//      ck-phone stopped and its forwards removed, the passing files and the session lease removed. The ticks, the ↓ line,
//      the way (FRANKFURT / CROATIA) and the service order are left as they are. What it was (aggregate or one connection)
//      is kept in the bypass file.
// OFF: the bypass file removed, session-mode set to what was kept, then Session.open: exactly what a normal start does
//      (the keeper, the server, the tunnel when the mode was aggregate, with the kept ticks).
// It survives a restart (the file); `--bypass` starts the app straight into it; a start after OFF comes up in it.
import AppKit

extension Stripe {
    @objc func bypassPressed() {
        if bypassBusy { return }
        if Bypass.on { leaveBypass(how: "pressed") } else { enterBypass(how: "pressed") }
    }

    func enterBypass(how: String, quiet: Bool = false) {
        let wasAggregate = Bypass.saved()?.aggregate ?? Aggregation.aggregateMode
        if !Bypass.on { Bypass.write(aggregate: wasAggregate, how: how) }        // the gates close before anything else
        bypassBusy = true
        appendLog("\(logStamp()) BYPASS on (\(how)): the app takes itself out of the path and only watches; back to " +
                  (wasAggregate ? "aggregate (" + Aggregation.selected.joined(separator: " + ") + ")" : "one connection") + " when BYPASS ends")
        ClaudeDrops.stop()
        showBypass()
        if !quiet { show("BYPASS: taking the app out of the path…", Ink.amber, for: 10) }
        DispatchQueue.global().async {
            let said = Stripe.bypassCleanUp()
            for l in said { appendLog("\(logStamp()) BYPASS: \(l)") }
            DispatchQueue.main.async {
                self.bypassBusy = false
                self.showBypass()
                self.bypassPing()
                if !quiet { self.show("BYPASS: the app does nothing to the connection, it only shows the speed", Ink.amber, for: 12) }
            }
        }
    }

    func leaveBypass(how: String) {
        let saved = Bypass.saved()
        let aggregate = saved?.aggregate ?? false
        bypassBusy = true
        Bypass.clear()
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        try? (aggregate ? "aggregate\n" : "one\n").write(to: Session.modeFile, atomically: true, encoding: .utf8)
        appendLog("\(logStamp()) BYPASS off (\(how)): back to " + (aggregate ? "aggregate (" + Aggregation.selected.joined(separator: " + ") + ")" : "one connection, the keeper"))
        show("BYPASS off: " + (aggregate ? "the ticked lines again" : "the keeper again"), Ink.green, for: 8)
        showBypass()
        DispatchQueue.global().async {
            Session.open { appendLog("\(logStamp()) \($0)") }
            DispatchQueue.main.async {
                self.bypassBusy = false
                self.bypassOnline = nil
                self.bypassMisses = 0; self.bypassDownSince = nil
                ClaudeDrops.start()
                self.showBypass(); self.scanLines(); self.layoutLines()
            }
        }
    }

    // Off the main thread. The clean-up OFF does (OnOff.cleanUp), without quitting and without touching OFF's own keys.
    static func bypassCleanUp() -> [String] {
        var said: [String] = []
        if Aggregation.aggregateMode || FileManager.default.fileExists(atPath: Aggregation.tunnelFlag.path) || Aggregation.systemProxyIsOn() {
            said += Aggregation.setMode(false)                    // the flag, the proxy, the server booted out and disabled
        } else {
            Aggregation.aggregateMode = false
            let domain = "gui/\(getuid())"
            shell("/bin/launchctl", ["bootout", "\(domain)/\(CKAggregateLabel)"])
            shell("/bin/launchctl", ["disable", "\(domain)/\(CKAggregateLabel)"])
        }
        if Aggregation.tunnelInstalled {
            for _ in 0..<20 where Aggregation.tunnelUp { usleep(250_000) }
            said.append(Aggregation.tunnelUp ? "the tunnel still up after 5 s (its helper takes it down within seconds)" : "the tunnel down, the Mac straight on its lines")
        }
        if Aggregation.systemProxyIsOn() { said += Aggregation.systemProxy(false) }
        let domain = "gui/\(getuid())"
        shell("/bin/launchctl", ["bootout", "\(domain)/\(CKAgentLabel)"])
        shell("/bin/launchctl", ["disable", "\(domain)/\(CKAgentLabel)"])
        said.append("the keeper stopped and kept from starting at login")
        if let adb = Phones.adb {
            for p in Phones.list() {
                shell(adb, ["-s", p.serial, "shell", "pkill", "-f", Phones.remote], timeout: 8)
                shell(adb, ["-s", p.serial, "forward", "--remove", "tcp:\(p.port)"], timeout: 8)
                said.append("\(p.name): ck-phone stopped, port forward removed")
            }
        }
        for f in ["aggregate-rescan", "aggregate-rescan-done", "command.json", "speedtest.json.lock", "speedtest.hold"] {
            try? FileManager.default.removeItem(at: Paths.support.appendingPathComponent(f))
        }
        try? FileManager.default.removeItem(at: Session.lease)
        said.append("nothing of the app left in the path; the ticks, the download line and the way kept")
        return said
    }

    func showBypass() {
        let on = Bypass.on
        let t = on ? "BYPASS ON" : "BYPASS OFF"
        if bypassWord.title != t { bypassWord.title = t }
        bypassWord.contentTintColor = bypassBusy ? Ink.yellow : on ? Ink.amber : Ink.grey
        bypassWord.setAccessibilityValue(on ? "on" : "off")
        bypassWord.toolTip = on
            ? "BYPASS is on: the app does nothing to the connection (no aggregation, no tunnel, no proxy, no Wi-Fi switching, no route repair, no automatic tests); it only shows the speed and whether the internet answers. Click: back to " + ((Bypass.saved()?.aggregate ?? false) ? "the ticked lines (" + Aggregation.selected.joined(separator: " + ") + ")" : "one connection with the keeper") + "."
            : "BYPASS: take the app out of the path completely; it stays open as a monitor of the speed and the internet. The ticks are kept"
    }

    // The one probe that stays in BYPASS (the green / red dot): one ping to 1.1.1.1 over the Mac's own route, every 15 s.
    // v100 (5.12.2026, "my connection is coming on and offline"): v97-v99 called ONE lost ping an outage, and the menu bar
    // showed the red cross for it. Measured 5.12.2026 10:20: the watch said "does not answer" while an independent probe
    // every 2 s (1.1.1.1, 8.8.8.8, DNS, HTTPS) answered every time, the Wi-Fi associated, the DHCP lease bound; the hotspot
    // loses about 1 ping in 40. LESSONS "Ping and HTTP, not ping alone" now holds here too:
    //  - a lost ping asks a second opinion at once (2 pings to 8.8.8.8, then the HTTP probe); if either answers, the
    //    internet is up and the loss is only counted (one line an hour);
    //  - only when all three are silent is it a miss; a miss re-checks in 5 s; two misses in a row are an OUTAGE, logged
    //    with the interface and the hop that broke (no default route / the gateway silent / past the gateway), and its
    //    length when it ends. Only a confirmed outage turns the dot and the menu bar red.
    func bypassPing() {
        guard Bypass.on, !bypassPinging else { return }
        bypassPinging = true
        let httpURL = Config.load().httpProbe
        DispatchQueue.global().async {
            let r = shell("/sbin/ping", ["-c", "1", "-t", "3", "1.1.1.1"], timeout: 6)
            var ms: Double?
            if r.status == 0, let m = r.out.range(of: #"time=([0-9.]+)"#, options: .regularExpression) { ms = Double(r.out[m].dropFirst(5)) }
            var up = ms != nil, lone = false, hop = ""
            if !up {
                up = shell("/sbin/ping", ["-c", "2", "-i", "0.5", "-t", "3", "8.8.8.8"], timeout: 6).status == 0
                    || Net.http(httpURL) == true
                lone = up
                if !up { hop = Stripe.bypassHop() }
            }
            DispatchQueue.main.async {
                self.bypassPinging = false
                guard Bypass.on else { return }
                let was = self.bypassOnline
                if lone { self.bypassLoneLosses += 1 }
                if up {
                    self.bypassMisses = 0
                    if was == false {
                        let secs = self.bypassDownSince.map { Int(Date().timeIntervalSince($0)) } ?? 0
                        appendLog("\(logStamp()) BYPASS watch: the internet answers again after about \(secs) s (it broke: \(self.bypassDownHop))")
                    }
                    self.bypassOnline = true
                    self.bypassPingMs = ms
                    self.bypassDownSince = nil
                } else {
                    self.bypassMisses += 1
                    if self.bypassMisses == 1 {
                        self.bypassDownSince = Date().addingTimeInterval(-3)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.bypassPing() }
                    } else if was != false {
                        self.bypassOnline = false
                        self.bypassPingMs = nil
                        self.bypassDownHop = hop
                        let since = self.bypassDownSince.map { DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .medium) } ?? "?"
                        appendLog("\(logStamp()) BYPASS watch: OUTAGE since \(since): 1.1.1.1, 8.8.8.8 and the HTTP probe silent twice in a row; \(hop)")
                    }
                }
                if Date().timeIntervalSince(self.bypassLossHour) >= 3600 {
                    if self.bypassLoneLosses > 0 {
                        appendLog("\(logStamp()) BYPASS watch: \(self.bypassLoneLosses) lone lost ping(s) to 1.1.1.1 in the last hour; 8.8.8.8 or HTTP answered each time (not outages)")
                    }
                    self.bypassLoneLosses = 0
                    self.bypassLossHour = Date()
                }
            }
        }
    }

    // v100: where a confirmed outage broke, in words: the interface under the default route, its gateway, and whether the
    // gateway (the hotspot phone, the router) still answers. Read-only commands only (route get, ping): allowed in BYPASS.
    static func bypassHop() -> String {
        let out = shell("/sbin/route", ["-n", "get", "default"], timeout: 5).out
        var iface: String?, gw: String?
        for line in out.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("interface:") { iface = String(t.dropFirst(10)).trimmingCharacters(in: .whitespaces) }
            if t.hasPrefix("gateway:") { gw = String(t.dropFirst(8)).trimmingCharacters(in: .whitespaces) }
        }
        guard let iface else { return "no default route (the link or DHCP is gone)" }
        let name = Net.displayName(iface)
        guard let gw, !gw.isEmpty else { return "\(name) (\(iface)) has a route but no gateway" }
        let gwUp = shell("/sbin/ping", ["-c", "2", "-i", "0.5", "-t", "2", gw], timeout: 5).status == 0
        return gwUp
            ? "past the gateway \(gw) on \(name) (\(iface)): the link is up, the provider or the phone's mobile data is not"
            : "the gateway \(gw) on \(name) (\(iface)) does not answer: the Wi-Fi / cable link or the hotspot itself"
    }

    // a path-changing click while bypassed: said, nothing done
    func refusedInBypass(_ what: String) -> Bool {
        guard Bypass.gate(what) else { return false }
        appendLog("\(logStamp()) \(what) not done: BYPASS is on")
        show("BYPASS is on: the app does not touch the connection. Press BYPASS first", Ink.amber, for: 8)
        return true
    }
}

// `--selftest-bypass` (CI): the whole stripe started in BYPASS, every timer let run for 25 s (the start's speed test at 20 s,
// the route repair at 10 s, the health probe at 6 s, the data balance, the agents every 60 s are reached at start), then:
// every gate that was reached is listed, no path-changing call may have reached nets 2 or 3, and every command run is printed.
enum BypassSelftest {
    static func run(_ stripe: Stripe) -> Never {
        RunLoop.current.run(until: Date().addingTimeInterval(25))
        stripe.setTicks(["Something"])                       // a click on a tick while bypassed
        stripe.pickRoute(.aggregate)                         // and on AGGREGATE
        Aggregation.apply(true); _ = Aggregation.setMode(true); _ = Net.prefer("en0")   // net 2, called on purpose: must refuse
        let netsHeld = !FileManager.default.fileExists(atPath: Aggregation.tunnelFlag.path) && !Aggregation.aggregateMode
        let refusedProbe = shell("/usr/sbin/networksetup", ["-setairportpower", "en0", "off"]).status == 126   // net 3
        Bypass.lock.lock()
        let gated = Bypass.gated, refused = Bypass.refused, ran = Bypass.ran
        Bypass.lock.unlock()
        let expected = ["the session opened (keeper, server, tunnel)", "the LaunchAgents loaded", "route repair (every 30 s)", "health probe (every 20 s)",
                        "the data balance at start", "the speed test at start", "phones over adb (scan)", "the Wi-Fi scan", "ticks applied",
                        "the Claude watcher", "the AGGREGATE / MAC / BOTH switch"]
        var bad: [String] = []
        for e in expected where gated[e] == nil { bad.append("gate not reached: \(e)") }
        // the four calls made on purpose above are the only refusals allowed
        let onPurpose: Set<String> = ["the tunnel or the proxy on", "the aggregation on", "the service order (en0 first)", "networksetup -setairportpower"]
        for r in refused where !onPurpose.contains(r) { bad.append("refused (an ungated path reached a network change): \(r)") }
        if !netsHeld { bad.append("the tunnel flag or the aggregate mode was set while bypassed") }
        if !refusedProbe { bad.append("shell() ran networksetup -setairportpower while bypassed") }
        print("BYPASS gates reached: " + gated.sorted { $0.key < $1.key }.map { "\($0.key) ×\($0.value)" }.joined(separator: "; "))
        print("BYPASS refusals: " + (refused.isEmpty ? "none" : refused.joined(separator: "; ")))
        print("BYPASS commands run in 25 s (\(ran.count)): " + Dictionary(grouping: ran, by: { $0 }).map { "\($0.key) ×\($0.value.count)" }.sorted().joined(separator: "; "))
        for b in bad { print("FAIL \(b)") }
        print(bad.isEmpty ? "BYPASS SELFTEST PASS (\(expected.count) gates, nets 2 and 3 refused)" : "BYPASS SELFTEST FAIL: \(bad.count)")
        Bypass.clear()
        exit(bad.isEmpty ? 0 : 1)
    }
}
