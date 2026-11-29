// AGGREGATION (v13, Marko 18.10.2026, requests 26–28): what the stripe and the aggregation server (ck-aggregate) share.
// The connections ticked in the stripe's drop-down are joined; none ticked means aggregation is off ("If he deselects
// everything, then it means we are exiting aggregation mode"). On, macOS's SOCKS proxy of every network service points
// at the server on 127.0.0.1:8857; off, it is switched off again, and nothing goes through the server.
import Foundation

// A TEST COPY (request 55, 31.10.2026): CK_AGG_PORT and CK_AGG_SELECTION give a second server its own port and its own
// ticks, so every combination of lines can be stressed while the real one (8857) keeps carrying the Mac. CK_AGG_TEST
// keeps it away from the real server's files (the port registry, ⟳, the plug-in ticks).
let aggEnv = ProcessInfo.processInfo.environment
let aggPort: UInt16 = UInt16(aggEnv["CK_AGG_PORT"] ?? "") ?? 8857
let aggTestCopy = aggEnv["CK_AGG_TEST"] != nil
let CKAggregateLabel = "com.mantra.connectionkeeper.aggregate"

enum Aggregation {
    static let selection = aggEnv["CK_AGG_SELECTION"].map { URL(fileURLWithPath: $0) } ?? Paths.support.appendingPathComponent("aggregate-selection.json")
    static let speeds = Paths.support.appendingPathComponent("aggregate-speeds.json")
    // v41 (request 57): the lines of the last run, so a restarted server carries traffic at once (CK_AGG_LINES: a test copy's own)
    static let remembered = aggEnv["CK_AGG_LINES"].map { URL(fileURLWithPath: $0) } ?? Paths.support.appendingPathComponent("aggregate-lines.json")
    static let lastTest = Paths.support.appendingPathComponent("aggregate-test.json")
    static let changed = Notification.Name("ConnectionKeeperAggregationChanged")

    // The connections to join, by the name a person knows ("Something", "AX88179B"); the Wi-Fi by its network's name.
    static var selected: [String] {
        get { (try? Data(contentsOf: selection)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [] }
        set {
            try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
            try? JSONEncoder().encode(newValue).write(to: selection)
        }
    }
    static var on: Bool { aggregateMode && !selected.isEmpty }

    // v49 (request 69): the lines that are up but carry no data (the stripe's HTTPS probes), by name; the server leaves them
    // out of the join until they carry data again. Never all of them: with every ticked line dead the ticks stay.
    static let deadFile = Paths.support.appendingPathComponent("dead-lines.json")
    static var dead: [String] {
        get { (try? Data(contentsOf: deadFile)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [] }
        set { try? JSONEncoder().encode(newValue).write(to: deadFile, options: .atomic) }
    }
    static var joinable: [String] {
        let s = selected, d = Set(dead)
        let live = s.filter { !d.contains($0) }
        return live.isEmpty ? s : live
    }

    // THE MODE (request 34, Marko 18.10.2026: "After the last update, I don't have any connections ... make it simple to
    // switch mode in the application to aggregate or one connection. To simply and quickly overwrite our aggregation
    // services"). One connection: the helper's flag gone (utun99 down within 2 s), macOS's proxy off, the server stopped
    // and kept from starting at login, so nothing of the aggregation is left between the Mac and its line. Aggregate: the
    // server on and the ticked lines joined. The ticks are kept either way.
    static let modeFile = Paths.support.appendingPathComponent("mode")
    static var aggregateMode: Bool {
        get {
            if let m = try? String(contentsOf: modeFile, encoding: .utf8) { return m.hasPrefix("aggregate") }
            return FileManager.default.fileExists(atPath: tunnelFlag.path)
        }
        set {
            try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
            try? (newValue ? "aggregate\n" : "one\n").write(to: modeFile, atomically: true, encoding: .utf8)
        }
    }

    @discardableResult
    static func setMode(_ aggregate: Bool) -> [String] {
        if aggregate, Bypass.refuse("the aggregation on") { return ["BYPASS is on: the aggregation stays off"] }
        aggregateMode = aggregate
        let domain = "gui/\(getuid())", agent = "\(domain)/\(CKAggregateLabel)"
        let plist = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(CKAggregateLabel).plist").path
        if aggregate {
            shell("/bin/launchctl", ["enable", agent])
            shell("/bin/launchctl", ["bootstrap", domain, plist])       // fails harmlessly when it is loaded already
            shell("/bin/launchctl", ["kickstart", agent])
            return ["mode aggregate, server started"] + (selected.isEmpty ? ["no line ticked: nothing joined yet"] : apply(true))
        }
        var said = apply(false)
        if !tunnelInstalled || systemProxyIsOn() { said += systemProxy(false) }
        shell("/bin/launchctl", ["bootout", agent])
        shell("/bin/launchctl", ["disable", agent])
        return ["mode one connection"] + said + ["server stopped"]
    }

    // v33 (request 50): macOS can mark the two LaunchAgents "not allowed in the background" (Login Items), and then
    // after a restart neither the keeper nor the server is loaded; a kickstart alone finds nothing. The stripe itself
    // starts at login, so it loads them by hand: the keeper always, the server in aggregate mode. Returns what it loaded.
    @discardableResult
    static func ensureAgents() -> [String] {
        if Bypass.gate("the LaunchAgents loaded") { return [] }
        let domain = "gui/\(getuid())"
        var started: [String] = []
        for label in [CKAgentLabel] + (aggregateMode ? [CKAggregateLabel] : []) {
            guard shell("/bin/launchctl", ["print", "\(domain)/\(label)"]).status != 0 else { continue }
            let plist = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist").path
            shell("/bin/launchctl", ["enable", "\(domain)/\(label)"])
            shell("/bin/launchctl", ["bootstrap", domain, plist])
            shell("/bin/launchctl", ["kickstart", "\(domain)/\(label)"])
            started.append(label)
        }
        return started
    }

    // THE VIRTUAL DEVICE (v14, request 33): when the root helper ck-tunnel is installed, aggregation on means the device
    // utun99, shown as mantra_networkaggregate, carries all internet traffic, and macOS's proxy setting stays off; the
    // helper follows this flag. Without the helper, the proxy setting as in v13.
    static let tunnelFlag = Paths.support.appendingPathComponent("tunnel-on")
    static let tunnelDevice = "utun99", tunnelName = "mantra_networkaggregate"
    static var tunnelInstalled: Bool { FileManager.default.fileExists(atPath: "/Library/LaunchDaemons/com.mantra.connectionkeeper.tunnel.plist") }
    static var tunnelUp: Bool {
        ((try? String(contentsOfFile: "/Library/PrivilegedHelperTools/com.mantra.connectionkeeper.tunnel/state", encoding: .utf8)) ?? "").hasPrefix("on")
    }

    // The one switch the ticks throw.
    @discardableResult
    static func apply(_ on: Bool) -> [String] {
        if on, Bypass.refuse("the tunnel or the proxy on") { return ["BYPASS is on: nothing joined"] }
        if tunnelInstalled {
            if on { FileManager.default.createFile(atPath: tunnelFlag.path, contents: Data()) }
            else { try? FileManager.default.removeItem(at: tunnelFlag) }
            let off = systemProxyIsOn() ? systemProxy(false) : []
            return ["\(tunnelName) \(on ? "asked up" : "asked down")"] + off
        }
        return systemProxy(on)
    }

    // RESCAN (v32, request 49: "how can I force it to recheck connections? ... I plugged in my phone, and it's not
    // automatically recognized. I want to have some kind of refresh or push button"). The stripe's ⟳ leaves the file
    // `aggregate-rescan`; the server takes it within a second, finds every device and phone again, checks every line,
    // and writes `aggregate-rescan-done` (when, and the lines it has now).
    static let rescanFile = Paths.support.appendingPathComponent("aggregate-rescan")
    static let rescanDone = Paths.support.appendingPathComponent("aggregate-rescan-done")
    static func requestRescan() {
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: rescanFile.path, contents: Data(ISO8601DateFormatter().string(from: Date()).utf8))
    }
    // The server's answer to a rescan asked at `since`: the names of its lines, or nil while it has not answered.
    static func rescanAnswer(since: Date) -> [String]? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: rescanDone.path),
              let m = a[.modificationDate] as? Date, m >= since.addingTimeInterval(-1),
              let s = try? String(contentsOf: rescanDone, encoding: .utf8) else { return nil }
        return s.components(separatedBy: "\n").dropFirst().filter { !$0.isEmpty }
    }

    // The server's own words (GET /status), or nil when it does not answer within a second.
    static func status() -> AggStatus? {
        let r = shell("/usr/bin/curl", ["-s", "-m", "1", "http://127.0.0.1:\(aggPort)/status"], timeout: 2)
        guard r.status == 0 else { return nil }
        return try? JSONDecoder().decode(AggStatus.self, from: Data(r.out.utf8))
    }

    // macOS's SOCKS proxy on every network service (the cables and the Wi-Fi) → the server, or off. The house stays
    // direct: *.local, the link-local and private ranges are bypassed.
    @discardableResult
    static func systemProxy(_ on: Bool) -> [String] {
        if on, Bypass.refuse("macOS's SOCKS proxy on") { return ["BYPASS is on: the proxy stays off"] }
        var said: [String] = []
        for s in Net.lanServices().map(\.name) + ["Wi-Fi"] {
            let r: (status: Int32, out: String)
            if on {
                r = shell("/usr/sbin/networksetup", ["-setsocksfirewallproxy", s, "127.0.0.1", String(aggPort)])
                shell("/usr/sbin/networksetup", ["-setproxybypassdomains", s, "*.local", "169.254/16", "192.168.0.0/16", "10.0.0.0/8", "172.16.0.0/12", "127.0.0.1", "localhost"])
            } else {
                r = shell("/usr/sbin/networksetup", ["-setsocksfirewallproxystate", s, "off"])
            }
            let out = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
            said.append("\(s): \(on ? "SOCKS → 127.0.0.1:\(aggPort)" : "SOCKS off")\(out.isEmpty ? "" : " (\(out))")")
        }
        return said
    }

    static func systemProxyIsOn() -> Bool {
        shell("/usr/sbin/networksetup", ["-getsocksfirewallproxy", "Wi-Fi"], timeout: 5).out.contains("Enabled: Yes")
    }
}

struct AggLine: Codable {
    let name: String, device: String, publicIP: String, gateway: String
    let mbps: Double, alive: Bool, active: Int, connections: Int, mbDown: Double, mbUp: Double
    var role: String? = nil              // v82 (request 91): "active", "standby" (NOTHING ONLY's waiting line), "fallback"
}
struct AggIgnored: Codable { let name: String, device: String, sameLineAs: String }
struct AggStatus: Codable { let version: Int, port: Int, lines: [AggLine], ignored: [AggIgnored] }

// The last `ck-aggregate test`: each line alone and all of them joined through the server, down and up, in Mbit/s.
struct AggTest: Codable {
    let at: Date, alone: [String: Double], aloneUp: [String: Double]?, joined: Double, joinedUp: Double?, mb: Double
    static func load() -> AggTest? {
        guard let d = try? Data(contentsOf: Aggregation.lastTest) else { return nil }
        let j = JSONDecoder(); j.dateDecodingStrategy = .iso8601
        return try? j.decode(AggTest.self, from: d)
    }
    func save() {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        try? e.encode(self).write(to: Aggregation.lastTest)
    }
}
