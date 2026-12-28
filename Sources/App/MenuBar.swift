// THE MENU BAR (v36, request 53, Marko 29.10.2026: "make my app, which is aggregating connections, appear as an icon on
// the menu bar ... It also needs to show current upload and download speeds. When I click on the icon, the user
// interface opens, and it has one LED: green if the internet is connected, and red if it's disconnected").
// The icon is the network symbol with the live internet speed beside it: download green, upload red, as on the stripe
// (no arrows, request of 18.10.2026), in Mbit/s, every number in a fixed slot so the menu bar never breathes
// (request 47). A click shows the stripe or hides it; the stripe remembers which. The minimize circle now hides the
// stripe to the icon. The one LED sits at the right end of the stripe's first row, away from the minimize circle
// (request 46 took the dot from beside it).
import AppKit

enum MenuBarPrefs {
    static let hiddenKey = "stripeHiddenInMenuBar"
    static var stripeHidden: Bool {
        get { UserDefaults.standard.bool(forKey: hiddenKey) }
        set { UserDefaults.standard.set(newValue, forKey: hiddenKey) }
    }
}

// iStat's way: "0.02 Mb/s", "12.3 Mb/s", "123 Mb/s"; "— Mb/s" while there is no reading.
func istatRate(_ bytesPerSecond: Double?) -> String {
    guard let b = bytesPerSecond else { return "— Mb/s" }
    let m = b * 8 / 1_000_000
    return (m < 10 ? String(format: "%.2f", m) : m < 100 ? String(format: "%.1f", m) : String(format: "%.0f", min(m, 9999))) + " Mb/s"
}

// Mbit/s in four places: " 0.0", " 9.9", "12.3", " 123", "1234" (figure spaces keep the width).
func menuBarRate(_ bytesPerSecond: Double?) -> String {
    guard let b = bytesPerSecond else { return "\u{2007}\u{2007}\u{2007}—" }
    let m = b * 8 / 1_000_000
    let s = m < 100 ? String(format: "%.1f", m) : String(format: "%.0f", min(m, 9999))
    return String(repeating: "\u{2007}", count: max(0, 4 - s.count)) + s
}

// The speed numbers' look, shared by the menu bar and `--print-bar-colour` (tests/bar_colour_test.py).
func menuBarSpeedAttrs(_ font: NSFont) -> [NSAttributedString.Key: Any] {
    let style = NSMutableParagraphStyle(); style.alignment = .right
    return [.font: font, .foregroundColor: Ink.kitOrange, .paragraphStyle: style]   // v104: the speed numbers in the kit orange
}

// A solid pixel of the numbers as they are really drawn, as #rrggbb.
func menuBarDrawnColour() -> String {
    let w = 200, h = 80
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return "no bitmap" }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
    ("88" as NSString).draw(in: NSRect(x: 0, y: 0, width: w, height: h), withAttributes: menuBarSpeedAttrs(.monospacedDigitSystemFont(ofSize: 60, weight: .bold)))
    NSGraphicsContext.restoreGraphicsState()
    guard let data = cg.data else { return "no pixels" }
    let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
    for i in stride(from: 0, to: w * h * 4, by: 4) where px[i + 3] == 255 {
        return String(format: "#%02x%02x%02x", px[i], px[i + 1], px[i + 2])
    }
    return "nothing drawn"
}

extension Stripe {
    func setUpMenuBar() {
        let item = MenuBarPlace.make()
        configureStatusButton(item)
        menuItem = item
        HoverCard.attach(to: item) { [weak self] in self?.hoverContent() ?? HoverCard.Content(name: "Network Aggregate Connection Keeper (Mantra)", what: "", state: "") }
        showMenuBarSpeed(nil, nil)
        led.translatesAutoresizingMaskIntoConstraints = false
        led.widthAnchor.constraint(equalToConstant: 12).isActive = true
        led.heightAnchor.constraint(equalToConstant: 12).isActive = true
        led.toolTip = "Internet: green connected, red disconnected"
        if MenuBarPrefs.stripeHidden { panel.orderOut(nil) }
        // v55: next to iStat Menus' network item, kept there (see MenuBarPlace)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.checkMenuPlace(tries: 2) }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.checkMenuPlace(tries: 2) }
        }
    }

    /// the hover card (kit menubar-hover): what it is and what it is doing now
    func hoverContent() -> HoverCard.Content {
        let up = internetUp()
        let fallback = NothingOnly.state?.hasPrefix("standby") == true
        let mode = Aggregation.on ? "Aggregating: " + String((agg?.lines.count ?? 0)) + " lines joined" : "Single line"
        var lines = [mode, "Interface: " + (iface ?? "none"),
                     "Speed: down " + istatRate(lastMenuSpeed.0) + " / up " + istatRate(lastMenuSpeed.1)]
        if let n = NothingOnly.state { lines.append("Nothing Only: " + n) }
        return HoverCard.Content(name: "Network Aggregate Connection Keeper (Mantra)", what: "Keeps the internet up and joins the Mac's lines into one",
            state: up ? (fallback ? "FALLBACK" : "ONLINE") : "OFFLINE", stateColor: up ? (fallback ? Ink.amber : Ink.green) : Ink.red, lines: lines)
    }

    func configureStatusButton(_ item: NSStatusItem) {
        if let b = item.button {
            b.imagePosition = .imageOnly
            b.target = self
            b.action = #selector(menuBarClicked)
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])     // v80: a right click opens FRANKFURT / CROATIA
            b.toolTip = "Network Aggregate Connection Keeper\nInternet speed now: upload on top, download below (as iStat Menus).\nTwo meters: download (green, arrow down) and upload (red, arrow up); a red cross: no internet. Click: the drop-down controller (Open Connection Keeper on top). Right click: FRANKFURT / CROATIA."
        }
    }

    // v56: measured on this Mac (13.11.2026, a test status item made from Python): the "NSStatusItem Preferred Position"
    // value only orders an item among the items that have a stored value (Control Centre, SoundSource, Hot ...). Any value
    // above about 650 lands at the left end of that group (x about 2056 on the BenQ); every item without a stored value
    // (iStat, Hammerspoon, Speechify, AutoRaise, BetterDisplay, Little Snitch, Claude ...) sits LEFT of that group in
    // launch order, and a new item without a value goes to the far left. So a key cannot put us beside iStat; only a
    // Cmd-drag by hand does, and macOS then stores the position. v55 recreated the item three times trying; v56 only logs
    // the distance once and leaves the item alone.
    func checkMenuPlace(tries: Int) {
        guard !menuPlaceLogged, let item = menuItem, let w = item.button?.window, let istat = MenuBarPlace.istatLeft() else { return }
        menuPlaceLogged = true
        appendLog("\(logStamp()) MENU BAR item right edge \(Int(w.frame.maxX)), iStat's network item left edge \(Int(istat)): \(Int(istat - w.frame.maxX)) pt apart (Cmd-drag it once to sit beside iStat; macOS keeps that)")
    }

    // v37 (request 54, Marko 29.10.2026: "Take a screenshot of the menu bar, and you will see another app which is
    // doing the counting. Please copy the same UI"): iStat Menus' network item, drawn the same way: a round dot, then
    // two small lines, upload on top and download below, "0.02 Mb/s", right aligned in a fixed width, in the menu bar's
    // own grey. The dot is our LED.
    func showMenuBarSpeed(_ down: Double?, _ up: Double?) {
        lastMenuSpeed = (down, up)
        guard let b = menuItem?.button else { return }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .regular)
        let lines = [istatRate(up), istatRate(down)]
        let textW = ceil(("88.88 Mb/s" as NSString).size(withAttributes: [.font: font]).width)
        // v98 (Marko 5.12.2026: "instead of having this dot, I want to have two kind of VU meters, same as Little Snitch,
        // which shows connection speed ... If there is a cross, then it's not connected to the internet"): the dot is now
        // two five-segment meters as Little Snitch draws them, download (arrow down, green, filling from the top) and
        // upload (arrow up, red, filling from the bottom), one segment per decade of Mbit/s (0.01, 0.1, 1, 10, 100).
        // No internet: both meters dark and a red cross over them. Amber download while NOTHING ONLY runs on fallback.
        let meter: CGFloat = 17, gap: CGFloat = 5, h: CGFloat = 22, pad: CGFloat = 5    // pad: room for the pipes (kit menubar-hover)
        let width = pad + meter + gap + textW + pad
        // v99 (Marko 5.12.2026: "the icons up and down are not exactly the same [as Little Snitch], please fix it"): drawn in
        // a plain subview of the button, as Claude Control draws its band, because a button image is shown dimmed by macOS
        // on this menu bar while Little Snitch's own view stays bright
        let view: MenuBarDrawing
        if let v = b.subviews.compactMap({ $0 as? MenuBarDrawing }).first { view = v } else {
            view = MenuBarDrawing(frame: .zero); b.addSubview(view)
        }
        view.paint = { [weak self, weak b] r in
            guard let self, let b else { return }
            b.effectiveAppearance.performAsCurrentDrawingAppearance {
                NSGraphicsContext.current?.cgContext.translateBy(x: pad, y: 0)
                let online = self.internetUp()
                let fallback = NothingOnly.state?.hasPrefix("standby") == true
                MeterIcon.draw(down: online ? down : nil, up: online ? up : nil, height: h,
                               downColor: fallback ? Ink.amber : MeterIcon.green, upColor: MeterIcon.red, crossed: !online)
                let attrs = menuBarSpeedAttrs(font)
                (lines[0] as NSString).draw(in: NSRect(x: meter + gap, y: h / 2 - 1, width: textW, height: 11), withAttributes: attrs)
                (lines[1] as NSString).draw(in: NSRect(x: meter + gap, y: 1, width: textW, height: 11), withAttributes: attrs)
            }
        }
        b.image = nil
        menuItem?.length = width
        view.frame = NSRect(x: 0, y: (b.bounds.height - h) / 2, width: width, height: h)
        view.needsDisplay = true
        b.title = ""
    }

    // Green while the internet answers: aggregating, a joined line alive; otherwise the keeper's last check and a road
    // to the internet at all.
    func internetUp() -> Bool {
        if Bypass.on { return iface != nil && bypassOnline != false }     // request 114: BYPASS's own ping
        if Aggregation.on, let a = agg { return a.lines.contains { $0.alive } }
        if let s = state, s.isFresh, s.lastCheck?.online == false { return false }
        return iface != nil
    }

    func showLed() {
        let up = internetUp()
        led.color = up ? Ink.green : Ink.red
        if up != lastMenuUp { lastMenuUp = up; showMenuBarSpeed(lastMenuSpeed.0, lastMenuSpeed.1) }   // the meters and the cross follow
    }

    // v43 (Marko 1.11.2026: "I have an icon on the menu bar. When I click it, nothing happens. When I click it, my user
    // interface should come in front and be on top"): the icon stands in the menu bar of every display, and the stripe
    // stayed on the MacBook while he clicked on the BenQ's, so the click hid or showed it where he was not looking.
    // Now a click brings the stripe to the display whose icon was clicked (top middle, unless it is on that display
    // already), on top of everything; only a click while it stands there, in front, hides it again.
    @objc func menuBarClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            let m = NSMenu()
            let on = BondConfigFile.load()?.on == true
            let f = NSMenuItem(title: "FRANKFURT (through the relay)", action: #selector(pickFrankfurt), keyEquivalent: ""); f.target = self; f.state = on ? .on : .off
            let c = NSMenuItem(title: "CROATIA (straight over my lines)", action: #selector(pickCroatia), keyEquivalent: ""); c.target = self; c.state = on ? .off : .on
            m.addItem(f); m.addItem(c)
            if let b = menuItem?.button { m.popUp(positioning: nil, at: NSPoint(x: 0, y: b.bounds.height + 4), in: b) }
            return
        }
        // request 106 (Marko 24.11.2026: "something similar as iSTAT drop-down menu, so not opening the interface itself"):
        // a left click opens or closes the drop-down controller (MenuDrop.swift); its first entry opens the window
        MenuDrop.toggle(self)
    }

    // The window in front on the display whose menu bar was clicked (the drop-down's "Open Connection Keeper").
    func bringStripe() {
        let m = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(m) } ?? menuItem?.button?.window?.screen ?? NSScreen.main
        MenuBarPrefs.stripeHidden = false
        if panel.isMiniaturized { panel.deminiaturize(nil) }         // v81: his click brings it out of the Dock
        if let f = minimizedFrame { minimizedFrame = nil; panel.setFrame(f, display: true) }
        if let s = screen, panel.screen != s {
            let v = s.visibleFrame
            panel.setFrameOrigin(NSPoint(x: v.midX - panel.frame.width / 2, y: v.maxY - panel.frame.height - 6))
        }
        keepOnScreen()
        applyOnTop()
        panel.collectionBehavior.insert(.moveToActiveSpace)          // v48: to his desktop on this click only
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.applyOnTop() }
        NSApp.activate(ignoringOtherApps: true)
        appendLog("\(logStamp()) MENU BAR drop-down: stripe in front on \(screen?.localizedName ?? "?")")
    }
}

// MY CONNECTION KEEPER ALWAYS AVAILABLE, BESIDE ISTAT (v55, Marko 13.11.2026: "please put My Connection Keeper Always
// Available in the menu bar. Make it start by system and let it be there, always positioned next to this ISTAT. They need
// to be next to each other; they are partners"). macOS keeps a status item's place in the defaults key
// "NSStatusItem Preferred Position <autosaveName>" (our own domain), the distance in points from the RIGHT edge of the
// menu bar display, read when the item is created. iStat's item is found by its window (owner "iStat Menus Status",
// layer 25, on the main display; its name "com.bjango.istatmenus.network" is only readable with the Screen Recording
// permission, so without it the leftmost iStat item on that display is used). Ours is put with its right edge at iStat's
// left edge: preferred = display width - iStat's x. iStat's own preferences are never written.
import ServiceManagement

enum MenuBarPlace {
    static let name = "ConnectionKeeperItem"
    static var key: String { "NSStatusItem Preferred Position " + name }

    // iStat's network item's left edge on the main display, in points (window coordinates, origin top-left).
    static func istatLeft() -> CGFloat? {
        let main = CGDisplayBounds(CGMainDisplayID())
        guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return nil }
        var xs: [(CGFloat, String)] = []
        for w in list where (w[kCGWindowOwnerName as String] as? String) == "iStat Menus Status" && (w[kCGWindowLayer as String] as? Int) == 25 {
            guard let b = w[kCGWindowBounds as String] as? [String: CGFloat], let x = b["X"], let wd = b["Width"], let h = b["Height"],
                  h <= 40, x >= main.minX, x + wd <= main.maxX else { continue }
            xs.append((x, (w[kCGWindowName as String] as? String) ?? ""))
        }
        if let n = xs.first(where: { $0.1.hasSuffix(".network") }) { return n.0 }
        return xs.map(\.0).min()
    }

    static func preferred() -> Double? {
        guard let x = istatLeft() else { return nil }
        return Double(CGDisplayBounds(CGMainDisplayID()).width - x)
    }

    // The item, with the position set first (nothing is written to iStat's domain).
    static func make() -> NSStatusItem {
        if let p = preferred() { UserDefaults.standard.set(p, forKey: key) }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = name
        item.isVisible = true
        return item
    }

    // At every start: the app is a login item, so the menu bar item is there after a restart, stripe shown or not.
    static func registerLogin() {
        let s = SMAppService.mainApp
        if s.status != .enabled {
            do { try s.register(); appendLog("\(logStamp()) LOGIN ITEM registered (status \(s.status.rawValue))") }
            catch { appendLog("\(logStamp()) LOGIN ITEM could not be registered: \(error.localizedDescription) (System Settings > General > Login Items)") }
        }
    }
}

// v98: Little Snitch's traffic meter, drawn in 16 x 22 pt: two columns of five bars with a small arrow at the end each
// column fills toward. Download on the left (arrow at the bottom, lit from the top), upload on the right (arrow on top,
// lit from the bottom). A lit bar per decade: > 0.01, 0.1, 1, 10, 100 Mbit/s.
enum MeterIcon {
    // measured from Little Snitch's item on this Mac (5.12.2026): 4 bars per column, 7 pt wide, 3 pt high, 1 pt apart,
    // a grey arrow at the end each column fills toward; lit green (download) and red (upload) at full strength, the rest grey
    static let green = NSColor(srgbRed: 0.36, green: 0.75, blue: 0.13, alpha: 1)
    static let red = NSColor(srgbRed: 1.0, green: 0.27, blue: 0.27, alpha: 1)
    static let grey = NSColor(white: 0.24, alpha: 1)
    static func level(_ bytesPerSecond: Double?) -> Int {
        guard let b = bytesPerSecond, b > 0 else { return 0 }
        let m = b * 8 / 1_000_000
        return [0.01, 0.1, 1, 10].filter { m >= $0 }.count
    }
    static func draw(down: Double?, up: Double?, height h: CGFloat, downColor: NSColor, upColor: NSColor, crossed: Bool) {
        let colW: CGFloat = 7, colGap: CGFloat = 3, barH: CGFloat = 3, barGap: CGFloat = 1, arrowH: CGFloat = 3
        let bars = 4
        let stackH = CGFloat(bars) * barH + CGFloat(bars - 1) * barGap
        let total = stackH + 1 + arrowH
        let y0 = (h - total) / 2                                   // bottom of the whole drawing (unflipped)
        func column(x: CGFloat, lit: Int, color: NSColor, arrowDown: Bool) {
            let barsBottom = arrowDown ? y0 + arrowH + 1 : y0
            for i in 0..<bars {                                   // i = 0 is the bottom bar
                let on = arrowDown ? i >= bars - lit : i < lit
                (on ? color : grey).setFill()
                NSRect(x: x, y: barsBottom + CGFloat(i) * (barH + barGap), width: colW, height: barH).fill()
            }
            let a = NSBezierPath()
            if arrowDown {
                a.move(to: NSPoint(x: x + 1, y: y0 + arrowH)); a.line(to: NSPoint(x: x + colW - 1, y: y0 + arrowH)); a.line(to: NSPoint(x: x + colW / 2, y: y0))
            } else {
                let t = y0 + stackH + 1
                a.move(to: NSPoint(x: x + 1, y: t)); a.line(to: NSPoint(x: x + colW - 1, y: t)); a.line(to: NSPoint(x: x + colW / 2, y: t + arrowH))
            }
            a.close(); grey.setFill(); a.fill()
        }
        column(x: 0, lit: crossed ? 0 : level(down), color: downColor, arrowDown: true)
        column(x: colW + colGap, lit: crossed ? 0 : level(up), color: upColor, arrowDown: false)
        if crossed {
            let w = colW * 2 + colGap, c = NSBezierPath()
            c.move(to: NSPoint(x: 0, y: y0)); c.line(to: NSPoint(x: w, y: y0 + total))
            c.move(to: NSPoint(x: 0, y: y0 + total)); c.line(to: NSPoint(x: w, y: y0))
            c.lineWidth = 2; c.lineCapStyle = .round; red.setStroke(); c.stroke()
        }
    }
}

/// v99: the menu-bar drawing as a view (clicks go through to the button)
final class MenuBarDrawing: NSView {
    var paint: ((NSRect) -> Void)?
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func draw(_ r: NSRect) { paint?(bounds) }
}
