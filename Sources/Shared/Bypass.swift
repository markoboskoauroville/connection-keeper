// BYPASS, A PURE MONITOR (request 114, Marko 29.11.2026: "When there is a bypass, this application doesn't do anything with
// connection, but I can keep my connection speed running in the menu bar so I can see Internet monitoring basically only").
//
// One file, Paths.support/bypass, is the switch for every process of the app (the stripe, connection-keeperd, ck-aggregate):
// while it is there NOTHING of the app touches the connection. It holds what was on before (the mode), so leaving BYPASS
// brings that back; the ticks, the ↓ line and the way are never touched by BYPASS. It survives a restart and a reboot.
//
// Three nets, one inside the other:
//   1. every timer and background path checks `Bypass.gate("what")` first and does nothing (the gates, listed in TAKEOVER);
//   2. the functions that change the path (Aggregation.apply/setMode/systemProxy/ensureAgents, Join.wifi, Net.prefer,
//      Net.setWifiPower, Phones.ensure, ServiceOrder.apply, RouteRepair) refuse by themselves;
//   3. shell() refuses every command that would change the network (networksetup -set…/-order…, launchctl
//      enable/bootstrap/kickstart, adb commands other than reading and our own clean-up, route, ifconfig/ipconfig set, sudo).
// The clean-up when BYPASS starts (the proxy off, launchctl bootout/disable, ck-phone stopped) is allowed through net 3.
// What stays alive: the interface byte counters (the live speed), a ping to 1.1.1.1 (the green/red dot), the Wi-Fi RSSI and
// the cable's link speed (read only), and whatever Marko clicks that only measures (a line TEST, HEALTH, the data balance).
import Foundation

enum Bypass {
    static var file: URL { Paths.support.appendingPathComponent("bypass") }

    // a stat, cheap enough for every second
    static var on: Bool { FileManager.default.fileExists(atPath: file.path) }

    struct Saved: Codable { var aggregate: Bool; var since: Date; var how: String }

    static func saved() -> Saved? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        let j = JSONDecoder(); j.dateDecodingStrategy = .iso8601
        return try? j.decode(Saved.self, from: d)
    }

    // writes the switch (the gates close at once); `aggregate` is the mode to come back to
    static func write(aggregate: Bool, how: String) {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        try? e.encode(Saved(aggregate: aggregate, since: Date(), how: how)).write(to: file, options: .atomic)
    }

    static func clear() { try? FileManager.default.removeItem(at: file) }

    // MARK: the record (for the log and for CI's --selftest-bypass)
    static let lock = NSLock()
    static var gated: [String: Int] = [:]          // the paths that would have acted and did not
    static var refused: [String] = []              // net 2 and 3: something reached a path-changing call anyway
    static var ran: [String] = []                  // every command shell() ran while bypassed (CI prints it)
    static var recordCommands = false

    // Net 1: true when BYPASS is on (the caller returns at once); counted under `what`.
    @discardableResult
    static func gate(_ what: String) -> Bool {
        guard on else { return false }
        lock.lock(); gated[what, default: 0] += 1; lock.unlock()
        return true
    }

    // Net 2: a path-changing function asked while bypassed. Logged once per kind and refused.
    static func refuse(_ what: String) -> Bool {
        guard on else { return false }
        lock.lock()
        let first = !refused.contains(what)
        refused.append(what)
        lock.unlock()
        if first { appendLog("\(logStamp()) BYPASS refused: \(what) (the app does nothing to the connection while BYPASS is on)") }
        return true
    }

    // Net 3: the command, or nil when it may run. Only consulted while BYPASS is on.
    static func refusal(_ path: String, _ args: [String]) -> String? {
        let tool = (path as NSString).lastPathComponent
        let a0 = args.first ?? ""
        switch tool {
        case "networksetup":
            if a0.hasPrefix("-get") || a0.hasPrefix("-list") || a0.hasPrefix("-print") || a0 == "-isnetworkserviceenabled" || a0 == "-version" { return nil }
            if a0 == "-setsocksfirewallproxystate", args.last == "off" { return nil }          // the clean-up
            return "networksetup \(a0)"
        case "launchctl":
            if ["print", "list", "bootout", "disable", "blame", "print-disabled"].contains(a0) { return nil }
            return "launchctl \(a0)"
        case "adb":
            var rest = args
            if rest.first == "-s", rest.count >= 2 { rest.removeFirst(2) }
            let c = rest.first ?? ""
            if ["devices", "get-state", "version"].contains(c) { return nil }
            if c == "forward", rest.dropFirst().first == "--remove" || rest.dropFirst().first == "--list" { return nil }
            if c == "shell", rest.dropFirst().first == "pkill" { return nil }                    // ck-phone stopped (the clean-up)
            return "adb \(rest.prefix(2).joined(separator: " "))"
        case "route": return args.contains("get") || args.contains("monitor") ? nil : "route \(a0)"
        case "ifconfig": return args.count <= 1 ? nil : "ifconfig \(args.joined(separator: " ").prefix(40))"
        case "ipconfig": return ["getoption", "getifaddr", "getpacket", "getsummary", "getv6packet", "ifcount", "getiflist"].contains(a0) ? nil : "ipconfig \(a0)"
        case "sudo": return tool
        case "python3":
            if let s = args.first, (s as NSString).lastPathComponent == "ck-wires" { return "ck-wires" }
            return nil
        default: return nil
        }
    }

    // shell()'s hook: nil = run it
    static func check(_ path: String, _ args: [String]) -> String? {
        guard on else { return nil }
        if let why = refusal(path, args) {
            lock.lock(); let first = !refused.contains(why); refused.append(why); lock.unlock()
            if first { appendLog("\(logStamp()) BYPASS refused the command \(why) (\(([path] + args).joined(separator: " ").prefix(100)))") }
            return why
        }
        if recordCommands { lock.lock(); ran.append(([(path as NSString).lastPathComponent] + args.prefix(3)).joined(separator: " ")); lock.unlock() }
        return nil
    }
}
