// Schnee – Desktop-Schnee für macOS
// Schnee fällt über den Bildschirm, bleibt auf Fenstern liegen,
// lässt sich mit der Maus wegschaufeln, und ein Räum-LKW räumt unten auf.

import Cocoa
import QuartzCore

let BIN: CGFloat = 3   // Breite einer Schnee-Spalte in Punkten

@inline(__always) func rnd(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat.random(in: a...b) }
@inline(__always) func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

// MARK: - Eiszapfen

struct Icicle {
    var col: Int          // Spalte (bei Fenster-Eiszapfen)
    var x: CGFloat        // x-Position (bei Eiszapfen am Bildschirmrand)
    var len: CGFloat
    var maxLen: CGFloat
    var w: CGFloat
    var rate: CGFloat
    var vis = true
    var hold: CGFloat = 0                                   // Zeit in voller Länge
    var fallAfter: CGFloat = CGFloat.random(in: 60...240)   // fällt nach 1–4 Minuten ab

    // wächst; gibt true zurück, wenn der Zapfen jetzt abfallen soll
    mutating func grow(_ dt: CGFloat) -> Bool {
        if len < maxLen {
            len = min(maxLen, len + rate * dt)
            return false
        }
        hold += dt
        if hold > fallAfter {
            len = 0
            hold = 0
            fallAfter = CGFloat.random(in: 60...240)
            maxLen = maxLen * CGFloat.random(in: 0.8...1.2)
            return true
        }
        return false
    }
}

struct FallingIcicle {
    var x: CGFloat
    var y: CGFloat
    var len: CGFloat
    var w: CGFloat
    var vy: CGFloat
}

// MARK: - Schneehaufen (auf einer Fensterkante oder dem Boden)

final class Pile {
    var frame: CGRect          // Koordinaten: Ursprung oben links
    var heights: [CGFloat]
    var ice: [CGFloat]                 // bläulicher Eis-Schnee (von zersprungenen Eiszapfen)
    var visible: [Bool]
    var icicles: [Icicle] = []
    var bottomIcicles: [Icicle] = []   // hängen an der Unterkante des Fensters
    var slideAcc: CGFloat = 0          // angesammelte Rutsch-Strecke (in Spalten)
    let maxH: CGFloat

    init(frame: CGRect, maxH: CGFloat) {
        self.frame = frame
        self.maxH = maxH
        let n = max(1, Int(ceil(frame.width / BIN)))
        heights = Array(repeating: 0, count: n)
        ice = Array(repeating: 0, count: n)
        visible = Array(repeating: true, count: n)
    }

    func makeBottomIcicles() {
        bottomIcicles.removeAll()
        var x: CGFloat = rnd(6, 24)
        while x < frame.width - 6 {
            let long = CGFloat.random(in: 0...1) < 0.2
            bottomIcicles.append(Icicle(col: 0, x: x, len: 0,
                                        maxLen: long ? rnd(22, 40) : rnd(5, 18),
                                        w: long ? rnd(6, 9) : rnd(3, 6),
                                        rate: rnd(0.3, 1.1)))
            x += rnd(14, 46)
        }
    }

    var count: Int { heights.count }
    var total: CGFloat { heights.reduce(0, +) }

    func index(_ x: CGFloat) -> Int? {
        let f = (x - frame.minX) / BIN
        if f < 0 { return nil }
        let i = Int(f)
        return i < count ? i : nil
    }
    func colX(_ i: Int) -> CGFloat { frame.minX + (CGFloat(i) + 0.5) * BIN }
    func surface(_ i: Int) -> CGFloat { frame.minY - heights[i] - ice[i] }

    func add(_ i: Int, _ amount: CGFloat) {
        heights[i] = min(maxH, heights[i] + amount)
        settle(i)
    }

    // Schnee rutscht seitlich ab, wenn es zu steil wird
    func settle(_ start: Int) {
        var i = start
        for _ in 0..<12 {
            var best = -1
            var bestD: CGFloat = 2.0
            for j in [i - 1, i + 1] where j >= 0 && j < count && visible[j] {
                let d = heights[i] - heights[j]
                if d > bestD { bestD = d; best = j }
            }
            if best < 0 { return }
            let m = bestD * 0.5
            heights[i] -= m
            heights[best] += m
            i = best
        }
    }

    func resize(width: CGFloat) {
        let n = max(1, Int(ceil(width / BIN)))
        if n == count { return }
        var nh = Array(repeating: CGFloat(0), count: n)
        for k in 0..<n {
            let src = Int(CGFloat(k) / CGFloat(n) * CGFloat(count))
            nh[k] = heights[min(count - 1, src)]
        }
        heights = nh
        ice = Array(repeating: 0, count: n)
        visible = Array(repeating: true, count: n)
    }
}

// MARK: - Schneeflocke / Schneeklumpen

struct Flake {
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var r: CGFloat
    var phase: CGFloat
    var clump: Bool   // geworfener Klumpen (Schwerkraft) statt schwebender Flocke
    var ice = false   // bläuliches Eisstück
}

// MARK: - Die Schnee-Ansicht

final class SnowView: NSView {
    override var isFlipped: Bool { true }

    var flakes: [Flake] = []
    var piles: [Int: Pile] = [:]
    var ground = Pile(frame: .zero, maxH: 70)
    var truckX: CGFloat? = nil
    var time: CGFloat = 0
    var wind: CGFloat = 0
    var lastMouse: CGPoint? = nil
    var mouse = CGPoint(x: -999, y: -999)
    var mouseDir: CGFloat = 1
    var shovelAlpha: CGFloat = 0
    var shovelJob: (id: Int, xr: CGFloat, dir: CGFloat)? = nil
    var frameCounter = 0
    var topY: CGFloat = 0            // Unterkante der Menüleiste
    var topIcicles: [Icicle] = []
    var falling: [FallingIcicle] = []
    var shovelInterval: CGFloat = 180    // Schaufel: alle 3 Minuten
    var shovelTimer: CGFloat = 0
    var truckInterval: CGFloat = 300     // Schneefräse: alle 5 Minuten
    var truckTimer: CGFloat = 0
    var shovelQueue: [Int] = []

    var snowing = true
    var intensity: CGFloat = 1
    var autoPlow = true
    let maxParticles = 3000

    let snowFill = CGColor(red: 0.97, green: 0.98, blue: 1.0, alpha: 0.97)
    let snowEdge = CGColor(red: 0.55, green: 0.63, blue: 0.75, alpha: 0.75)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        resetAll()
    }
    required init?(coder: NSCoder) { fatalError("nicht benutzt") }

    func resetAll() {
        piles.removeAll()
        flakes.removeAll()
        truckX = nil
        shovelJob = nil
        shovelQueue.removeAll()
        falling.removeAll()
        ground = Pile(frame: CGRect(x: 0, y: bounds.height, width: bounds.width, height: 0), maxH: 70)
        for _ in 0..<Int(260 * intensity) { spawnFlake(initial: true) }
        topIcicles.removeAll()
        var x: CGFloat = rnd(4, 20)
        while x < bounds.width - 4 {
            let long = CGFloat.random(in: 0...1) < 0.25
            topIcicles.append(Icicle(col: 0, x: x, len: 0,
                                     maxLen: long ? rnd(26, 48) : rnd(6, 22),
                                     w: long ? rnd(7, 10) : rnd(4, 7),
                                     rate: rnd(0.4, 1.4)))
            x += rnd(12, 44)
        }
    }

    func meltAll() {
        for p in piles.values { for i in 0..<p.count { p.heights[i] = 0 } }
        for i in 0..<ground.count { ground.heights[i] = 0; ground.ice[i] = 0 }
        for p in piles.values {
            p.icicles.removeAll()
            for k in p.bottomIcicles.indices { p.bottomIcicles[k].len = 0 }
        }
        for k in topIcicles.indices { topIcicles[k].len = 0 }
        flakes.removeAll { $0.clump }
    }

    func startTruck() { if truckX == nil { truckX = -60 } }

    // MARK: Erzeugen

    func spawnFlake(initial: Bool) {
        let r = rnd(0.8, 3.2)
        let y = initial ? rnd(-bounds.height * 0.3, bounds.height * 0.6) : rnd(-30, -4)
        flakes.append(Flake(x: rnd(-40, bounds.width + 40), y: y,
                            vx: 0, vy: 22 + r * 15, r: r,
                            phase: rnd(0, 100), clump: false))
    }

    func spawnClump(x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat, r: CGFloat) {
        if flakes.count >= maxParticles { return }
        flakes.append(Flake(x: x, y: y, vx: vx, vy: vy, r: r, phase: 0, clump: true))
    }

    // Schnee von einem Haufen herunterfallen lassen
    func spill(_ p: Pile, vx: CGFloat, vy: CGFloat) {
        for ic in p.icicles where ic.col < p.count {
            breakIcicle(x: p.colX(ic.col), base: p.frame.minY, len: ic.len)
        }
        p.icicles.removeAll()
        for k in p.bottomIcicles.indices {
            let ic = p.bottomIcicles[k]
            if ic.vis && ic.len > 2 { breakIcicle(x: p.frame.minX + ic.x, base: p.frame.maxY, len: ic.len) }
            p.bottomIcicles[k].len = 0
        }
        for i in 0..<p.count where p.visible[i] && p.heights[i] > 0.4 {
            let h = p.heights[i]
            let n = min(3, Int(h / 3) + 1)
            for _ in 0..<n where CGFloat.random(in: 0...1) < 0.5 {
                spawnClump(x: p.colX(i), y: p.surface(i) + rnd(0, h),
                           vx: vx + rnd(-40, 40), vy: vy + rnd(-60, 20), r: rnd(1.2, 2.6))
            }
            p.heights[i] = 0
        }
    }

    // Schnee bleibt beim Verschieben (größtenteils) an Ort und Stelle,
    // was über die Kante hinausgeht, fällt seitlich herunter
    func slide(_ p: Pile, dx: CGFloat) {
        p.slideAcc += -dx * 0.85 / BIN
        while abs(p.slideAcc) >= 1 {
            let n = p.count
            if p.slideAcc < 0 {
                // Fenster nach rechts: Schnee wandert nach links und fällt links herunter
                dropAtEdge(p, h: p.heights[0], x: p.frame.minX, dir: -1)
                for i in 0..<(n - 1) { p.heights[i] = p.heights[i + 1] }
                p.heights[n - 1] = 0
                p.slideAcc += 1
            } else {
                dropAtEdge(p, h: p.heights[n - 1], x: p.frame.maxX, dir: 1)
                for i in stride(from: n - 1, to: 0, by: -1) { p.heights[i] = p.heights[i - 1] }
                p.heights[0] = 0
                p.slideAcc -= 1
            }
        }
        p.icicles.removeAll()
    }

    func dropAtEdge(_ p: Pile, h: CGFloat, x: CGFloat, dir: CGFloat) {
        if h < 0.4 { return }
        var y = p.frame.minY - h
        while y < p.frame.minY {
            if CGFloat.random(in: 0...1) < 0.6 {
                spawnClump(x: x + dir * rnd(1, 4), y: y, vx: dir * rnd(10, 50), vy: rnd(0, 40), r: rnd(1.2, 2.6))
            }
            y += 2.5
        }
    }

    // MARK: Fenster einlesen

    func refreshWindows() {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly],
                                                    kCGNullWindowID) as? [[String: Any]] else { return }
        let me = Int(getpid())
        let screen = bounds
        var order: [Int] = []
        var frames: [Int: CGRect] = [:]
        var dump = ""
        let doDump = frameCounter % 600 == 6

        // Stage Manager: Programme, die links als Vorschaubild liegen, haben dieselben
        // Maße wie ein WindowManager-Fenster – die bekommen keinen Schnee.
        var stageRects: [CGRect] = []
        for w in info where (w[kCGWindowOwnerName as String] as? String) == "WindowManager" {
            if let bd = w[kCGWindowBounds as String] as? [String: Any],
               let r = CGRect(dictionaryRepresentation: bd as CFDictionary),
               r.width < screen.width * 0.9 { stageRects.append(r) }
        }

        for w in info {
            guard let layer = w[kCGWindowLayer as String] as? Int,
                  let pid = w[kCGWindowOwnerPID as String] as? Int, pid != me,
                  let id = w[kCGWindowNumber as String] as? Int,
                  let bd = w[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bd as CFDictionary) else { continue }
            let alpha = (w[kCGWindowAlpha as String] as? Double) ?? 1
            if doDump {
                let on = (w[kCGWindowOwnerName as String] as? String) ?? "?"
                dump += "\(on)\tEbene \(layer)\tAlpha \(alpha)\t\(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))x\(Int(rect.height))\n"
            }
            if alpha < 0.1 || rect.width < 80 || rect.height < 40 { continue }
            // normale Programmfenster (Ebene 0) und Schreibtisch-Widgets (Wetter, Kalender …)
            let owner = (w[kCGWindowOwnerName as String] as? String) ?? ""
            // Stage-Manager-Vorschaubilder (schräg gezeichnet) und Dock ignorieren
            if owner == "WindowManager" || owner == "Dock" || owner == "Fenstermanager" { continue }
            if stageRects.contains(where: { abs($0.minX - rect.minX) < 3 && abs($0.minY - rect.minY) < 3
                                         && abs($0.width - rect.width) < 3 && abs($0.height - rect.height) < 3 }) { continue }
            // nur normale Programmfenster – Widgets und Schreibtisch bekommen keinen Schnee
            if layer != 0 || owner.contains("Mitteilung") || owner.contains("Notification") { continue }
            if rect.width >= screen.width * 0.95 && rect.height >= screen.height * 0.9 && layer != 0 { continue }
            if !rect.intersects(screen) { continue }
            order.append(id)
            frames[id] = rect
        }

        if doDump {
            let url = URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Applications/Schnee/fenster-liste.txt")
            try? ("Bildschirm \(Int(screen.width))x\(Int(screen.height))\n" + dump)
                .write(to: url, atomically: true, encoding: .utf8)
        }

        // Geschlossene / minimierte Fenster: Schnee fällt herunter
        for (id, p) in piles where frames[id] == nil {
            spill(p, vx: 0, vy: 0)
            piles[id] = nil
        }

        // Bewegte / neue Fenster
        for id in order {
            let rect = frames[id]!
            if let p = piles[id] {
                if p.frame != rect {
                    let dx = rect.minX - p.frame.minX
                    let dy = rect.minY - p.frame.minY
                    if abs(dy) > 60 && abs(dy) > abs(dx) {
                        // Fenster schnell hoch/runter bewegt: Schnee wird abgeschüttelt
                        spill(p, vx: rnd(-40, 40), vy: -abs(dy) * 2 - 80)
                    } else if dx != 0 {
                        // seitlich verschoben: Schnee bleibt zurück und rutscht seitlich herunter
                        slide(p, dx: dx)
                    }
                    let widthChanged = abs(rect.width - p.frame.width) > 0.5
                    if widthChanged { p.resize(width: rect.width) }
                    p.frame = rect
                    if widthChanged { p.makeBottomIcicles() }
                }
            } else {
                let np = Pile(frame: rect, maxH: 22)
                np.makeBottomIcicles()
                piles[id] = np
            }
        }

        // Sichtbarkeit der Oberkanten (verdeckt durch Fenster davor?)
        for (k, id) in order.enumerated() {
            guard let p = piles[id] else { continue }
            for i in 0..<p.count {
                let pt = P(p.colX(i), p.frame.minY - 3)
                var vis = pt.y > 0 && pt.x >= 0 && pt.x <= screen.width
                if vis {
                    for j in 0..<k where frames[order[j]]!.contains(pt) { vis = false; break }
                }
                p.visible[i] = vis
                if !vis { p.heights[i] = 0 }
            }
            for b in p.bottomIcicles.indices {
                let pt = P(p.frame.minX + p.bottomIcicles[b].x, p.frame.maxY + 3)
                var vis = pt.y < screen.height && pt.x >= 0 && pt.x <= screen.width
                if vis {
                    for j in 0..<k where frames[order[j]]!.contains(pt) { vis = false; break }
                }
                p.bottomIcicles[b].vis = vis
            }
        }
    }

    // MARK: Simulation

    func step(_ dt: CGFloat) {
        time += dt
        wind = 14 * sin(time * 0.07) + 7 * sin(time * 0.31)
        frameCounter += 1
        if frameCounter % 6 == 0 { refreshWindows() }

        if snowing {
            let target = Int(260 * intensity)
            var falling = 0
            for f in flakes where !f.clump { falling += 1 }
            let need = min(target - falling, 12)
            if need > 0 { for _ in 0..<need { spawnFlake(initial: false) } }
        }

        handleMouse(dt)
        updateIcicles(dt)
        updateFlakes(dt)
        updateTruck(dt)
        updateShovelJob(dt)
        updateFalling(dt)

        // regelmäßig räumen – Schaufel und Raupe mit eigenen Zeiten, nie gleichzeitig
        let shovelBusy = shovelJob != nil || !shovelQueue.isEmpty
        if autoPlow {
            shovelTimer += dt
            truckTimer += dt
            if shovelTimer >= shovelInterval && truckX == nil && !shovelBusy {
                shovelTimer = 0
                queueShovels()
            } else if truckTimer >= truckInterval && !shovelBusy && truckX == nil {
                truckTimer = 0
                startTruck()
            }
        }
        while shovelJob == nil, let id = shovelQueue.first {
            shovelQueue.removeFirst()
            startShovel(on: id)
        }
        if autoPlow && shovelJob == nil && truckX == nil && frameCounter % 30 == 0 { startShovel(minAvg: 12) }

        if autoPlow && truckX == nil && shovelJob == nil && shovelQueue.isEmpty && ground.total / CGFloat(max(1, ground.count)) > 28 {
            startTruck()
        }
        needsDisplay = true
    }

    func updateFlakes(_ dt: CGFloat) {
        let W = bounds.width, H = bounds.height
        let allPiles = Array(piles.values) + [ground]
        var out: [Flake] = []
        out.reserveCapacity(flakes.count)

        for var f in flakes {
            if f.clump {
                f.vy += 1100 * dt
                f.vx -= f.vx * min(1, 0.8 * dt)
            } else {
                f.phase += dt
                let tvx = wind * (0.6 + f.r * 0.2) + sin(f.phase * 1.4) * 10
                let tvy = 22 + f.r * 15
                let k = min(1, 2 * dt)
                f.vx += (tvx - f.vx) * k
                f.vy += (tvy - f.vy) * k
            }
            let y0 = f.y
            f.x += f.vx * dt
            f.y += f.vy * dt

            if f.vy > 0 {
                var best = CGFloat.greatestFiniteMagnitude
                var hit: Pile? = nil
                var hitI = 0
                for p in allPiles {
                    guard let i = p.index(f.x), p.visible[i] else { continue }
                    let s = p.surface(i)
                    if y0 <= s && f.y >= s && s < best { best = s; hit = p; hitI = i }
                }
                if let p = hit {
                    if f.ice && p === ground {
                        ground.ice[hitI] = min(30, ground.ice[hitI] + f.r * 1.2)
                        continue
                    }
                    let amount = f.clump ? f.r * 1.3 : f.r * 0.9 * max(1, intensity)
                    p.add(hitI, amount)
                    continue
                }
            }
            if f.y > H + 30 || f.x < -80 || f.x > W + 80 || f.y < -H { continue }
            out.append(f)
        }
        flakes = out
    }

    // MARK: Maus = Schneeschaufel

    func handleMouse(_ dt: CGFloat) {
        let m = NSEvent.mouseLocation
        let screenH = NSScreen.screens.first?.frame.height ?? bounds.height
        let p = P(m.x, screenH - m.y)
        mouse = p
        defer { lastMouse = p }

        // Schaufel einblenden, wenn die Maus in der Nähe von Schnee ist

        guard let lp = lastMouse, dt > 0 else { return }

        let vx = (p.x - lp.x) / dt
        let vy = (p.y - lp.y) / dt
        let speed = hypot(vx, vy)
        if abs(vx) > 30 { mouseDir = vx > 0 ? 1 : -1 }
        if speed < 20 { return }

        // Eiszapfen abschlagen
        for k in topIcicles.indices {
            let ic = topIcicles[k]
            if ic.len > 3 && abs(p.x - ic.x) < ic.w / 2 + 4 && p.y > topY - 2 && p.y < topY + ic.len {
                breakIcicle(x: ic.x, base: topY, len: ic.len)
                topIcicles[k].len = 0
            }
        }
        for pile in piles.values where p.y > pile.frame.maxY - 2 && p.y < pile.frame.maxY + 42 {
            for k in pile.bottomIcicles.indices {
                let ic = pile.bottomIcicles[k]
                let x = pile.frame.minX + ic.x
                if ic.vis && ic.len > 3 && abs(p.x - x) < ic.w / 2 + 4 && p.y < pile.frame.maxY + ic.len {
                    breakIcicle(x: x, base: pile.frame.maxY, len: ic.len)
                    pile.bottomIcicles[k].len = 0
                }
            }
        }
        for pile in piles.values {
            if p.y < pile.frame.minY - 2 || p.y > pile.frame.minY + 50 { continue }
            pile.icicles.removeAll { ic in
                guard ic.col < pile.count else { return true }
                let x = pile.colX(ic.col)
                if abs(p.x - x) < ic.w / 2 + 4 && p.y < pile.frame.minY + ic.len {
                    breakIcicle(x: x, base: pile.frame.minY, len: ic.len)
                    return true
                }
                return false
            }
        }

        // fallende Flocken wegwirbeln
        let R: CGFloat = 34
        for k in flakes.indices {
            let dx = flakes[k].x - p.x, dy = flakes[k].y - p.y
            let d2 = dx * dx + dy * dy
            if d2 < R * R {
                let d = max(1, sqrt(d2))
                let s = 1 - d / R
                flakes[k].vx += (vx * 0.5 + dx / d * 160) * s
                flakes[k].vy += (vy * 0.5 + dy / d * 160) * s
            }
        }

        // liegenden Schnee wegschaufeln (entlang des Mauswegs)
        let dist = hypot(p.x - lp.x, p.y - lp.y)
        let steps = max(1, min(40, Int(dist / 8)))
        let allPiles = Array(piles.values) + [ground]
        for s in 1...steps {
            let t = CGFloat(s) / CGFloat(steps)
            let q = P(lp.x + (p.x - lp.x) * t, lp.y + (p.y - lp.y) * t)
            for pile in allPiles { dig(pile, at: q, vx: vx, vy: vy) }
        }
    }

    func isNearSnow(_ q: CGPoint) -> Bool {
        for pile in Array(piles.values) + [ground] {
            guard let i = pile.index(q.x), pile.visible[i] else { continue }
            var h: CGFloat = 0
            let a = max(0, i - 5), b = min(pile.count - 1, i + 5)
            for k in a...b { h = max(h, pile.heights[k]) }
            if h > 1.5 && q.y > pile.frame.minY - h - 25 && q.y < pile.frame.minY + 8 { return true }
        }
        return false
    }

    func breakIcicle(x: CGFloat, base: CGFloat, len: CGFloat) {
        if len < 2 { return }
        falling.append(FallingIcicle(x: x, y: base, len: len, w: max(3, min(10, len * 0.25 + 3)), vy: 0))
    }

    func updateFalling(_ dt: CGFloat) {
        let floor = bounds.height
        falling = falling.filter { f in
            if f.y + f.len >= floor - 2 {
                // zerspringt am Boden und wird zu einem kleinen Schneehaufen
                if let c = ground.index(f.x) {
                    let spread = 6
                    for k in -spread...spread {
                        let i = c + k
                        if i < 0 || i >= ground.count { continue }
                        let w = CGFloat(spread + 1 - abs(k)) / CGFloat(spread + 1)
                        ground.ice[i] = min(30, ground.ice[i] + f.len * 0.22 * w)
                    }
                }
                for _ in 0..<min(16, Int(f.len / 2) + 4) {
                    spawnClump(x: f.x + rnd(-2, 2), y: floor - rnd(2, 6),
                               vx: rnd(-120, 120), vy: -rnd(80, 260), r: rnd(1, 2.2))
                    if !flakes.isEmpty && flakes[flakes.count - 1].clump { flakes[flakes.count - 1].ice = true }
                }
                return false
            }
            return true
        }
        for k in falling.indices {
            falling[k].vy += 1100 * dt
            falling[k].y += falling[k].vy * dt
        }
    }

    func updateIcicles(_ dt: CGFloat) {
        // am oberen Bildschirmrand: wachsen langsam
        for k in topIcicles.indices {
            let len = topIcicles[k].len
            if topIcicles[k].grow(dt) { breakIcicle(x: topIcicles[k].x, base: topY, len: len) }
        }
        // an Fensterkanten: entstehen unter dickem Schnee
        for p in piles.values {
            for k in p.bottomIcicles.indices {
                let len = p.bottomIcicles[k].len
                if p.bottomIcicles[k].grow(dt) && p.bottomIcicles[k].vis {
                    breakIcicle(x: p.frame.minX + p.bottomIcicles[k].x, base: p.frame.maxY, len: len)
                }
            }
            p.icicles.removeAll { ic in
                ic.col >= p.count || !p.visible[ic.col] || p.heights[ic.col] < 1
            }
            var dropped: [Int] = []
            for k in p.icicles.indices {
                let len = p.icicles[k].len
                if p.icicles[k].grow(dt) {
                    breakIcicle(x: p.colX(p.icicles[k].col), base: p.frame.minY, len: len)
                    dropped.append(k)
                }
            }
            for k in dropped.reversed() { p.icicles.remove(at: k) }
            if CGFloat.random(in: 0...1) < dt * 0.5 && p.icicles.count < Int(p.frame.width / 22) {
                let c = Int.random(in: 0..<p.count)
                if p.visible[c] && p.heights[c] > 6 && !p.icicles.contains(where: { abs($0.col - c) < 5 }) {
                    p.icicles.append(Icicle(col: c, x: 0, len: 0, maxLen: rnd(5, 24),
                                            w: rnd(4, 8), rate: rnd(0.8, 2.0)))
                }
            }
        }
    }

    func dig(_ pile: Pile, at q: CGPoint, vx: CGFloat, vy: CGFloat) {
        let R: CGFloat = 16
        if q.y > pile.frame.minY + 6 || q.y < pile.frame.minY - pile.maxH - 8 { return }
        if q.x < pile.frame.minX - R || q.x > pile.frame.maxX + R { return }
        let i0 = max(0, Int((q.x - R - pile.frame.minX) / BIN))
        let i1 = min(pile.count - 1, Int((q.x + R - pile.frame.minX) / BIN))
        if i0 > i1 { return }

        for i in i0...i1 where pile.visible[i] {
            let h = pile.heights[i] + pile.ice[i]
            if h < 0.3 { continue }
            let s = pile.surface(i)
            let fall = 1 - abs(pile.colX(i) - q.x) / R
            if fall <= 0 { continue }
            let reach = q.y + 5 - s
            if reach <= 0 { continue }
            let amount = min(h, reach) * fall
            let fromIce = min(pile.ice[i], amount)
            pile.ice[i] -= fromIce
            pile.heights[i] = max(0, pile.heights[i] - (amount - fromIce))

            var n = Int(amount / 2.2)
            if n == 0 && CGFloat.random(in: 0...1) < amount / 2.2 { n = 1 }
            for _ in 0..<min(n, 4) {
                spawnClump(x: pile.colX(i) + rnd(-1.5, 1.5),
                           y: s + rnd(0, max(0.1, min(h, reach))),
                           vx: vx * rnd(0.3, 0.7) + rnd(-60, 60),
                           vy: min(vy * rnd(0.3, 0.6), 0) - rnd(120, 320),
                           r: rnd(1.2, 2.8))
            }
        }
    }

    // MARK: Räum-LKW

    func updateTruck(_ dt: CGFloat) {
        guard var x = truckX else { return }
        x += 140 * dt
        truckX = x

        // Fräswalze nimmt den Schnee vorne auf …
        let g = bounds.height
        let i0 = max(0, Int((x + 2) / BIN))
        let i1 = min(ground.count - 1, Int((x + 42) / BIN))
        var moved: CGFloat = 0
        var movedIce: CGFloat = 0
        if i0 <= i1 {
            for i in i0...i1 {
                moved += ground.heights[i]; ground.heights[i] = 0
                movedIce += ground.ice[i]; ground.ice[i] = 0
            }
        }
        // … und das Auswurfrohr pustet ihn im hohen Bogen nach vorn
        let outlet = P(x + 40, g - 93)
        let n = min(30, Int(moved / 2.6) + (moved > 0.3 ? 1 : 0))
        for _ in 0..<n {
            spawnClump(x: outlet.x + rnd(-2, 2), y: outlet.y + rnd(-2, 2),
                       vx: rnd(380, 680), vy: -rnd(220, 460), r: rnd(1.3, 2.9))
        }
        let ni = min(12, Int(movedIce / 2.6) + (movedIce > 0.3 ? 1 : 0))
        for _ in 0..<ni {
            spawnClump(x: outlet.x, y: outlet.y, vx: rnd(380, 680), vy: -rnd(220, 460), r: rnd(1.2, 2.4))
            if let last = flakes.indices.last, flakes[last].clump { flakes[last].ice = true }
        }
        // ein bisschen Pulverschnee sprüht immer aus dem Rohr
        if CGFloat.random(in: 0...1) < 0.5 {
            flakes.append(Flake(x: outlet.x, y: outlet.y, vx: rnd(200, 420), vy: -rnd(80, 260),
                                r: rnd(0.6, 1.2), phase: 0, clump: true))
        }
        if x > bounds.width + 160 { truckX = nil }
    }

    // MARK: Schneeschaufel auf den Fenstern

    func cleanNow() {
        // erst die Schaufel, direkt danach die Raupe
        shovelTimer = 0
        truckTimer = truckInterval
        queueShovels()
    }

    func queueShovels() {
        shovelQueue = piles.filter { _, p in p.total > 20 }
            .sorted { $0.value.frame.minY < $1.value.frame.minY }
            .map { $0.key }
    }

    func startShovel(on id: Int) {
        guard let p = piles[id] else { return }
        let dir: CGFloat = Bool.random() ? 1 : -1
        shovelJob = (id, dir > 0 ? -12 : p.frame.width + 12, dir)
    }

    func startShovel(minAvg: CGFloat) {
        var best: (id: Int, avg: CGFloat)? = nil
        for (id, p) in piles {
            var sum: CGFloat = 0, n: CGFloat = 0
            for i in 0..<p.count where p.visible[i] { sum += p.heights[i]; n += 1 }
            if n < 10 { continue }
            let avg = sum / n
            if avg > minAvg && avg > (best?.avg ?? 0) { best = (id, avg) }
        }
        guard let b = best, let p = piles[b.id] else { return }
        let dir: CGFloat = Bool.random() ? 1 : -1
        shovelJob = (b.id, dir > 0 ? -12 : p.frame.width + 12, dir)
    }

    func updateShovelJob(_ dt: CGFloat) {
        guard var job = shovelJob else { return }
        guard let p = piles[job.id] else { shovelJob = nil; return }
        job.xr += job.dir * 150 * dt
        let bladeX = p.frame.minX + job.xr
        let lo = min(bladeX - job.dir * 4, bladeX + job.dir * 12)
        let hi = max(bladeX - job.dir * 4, bladeX + job.dir * 12)
        let i0 = max(0, Int((lo - p.frame.minX) / BIN))
        let i1 = min(p.count - 1, Int((hi - p.frame.minX) / BIN))
        var moved: CGFloat = 0
        if i0 <= i1 {
            for i in i0...i1 where p.visible[i] { moved += p.heights[i]; p.heights[i] = 0 }
        }
        if moved > 0 {
            let startIdx = job.dir > 0 ? i1 + 1 : i0 - 1
            let n = 8
            var sum: CGFloat = 0
            for k in 0..<n { sum += CGFloat(n - k) }
            var lost: CGFloat = 0
            for k in 0..<n {
                let idx = startIdx + Int(job.dir) * k
                let amt = moved * CGFloat(n - k) / sum
                if idx < 0 || idx >= p.count || !p.visible[idx] { lost += amt }
                else { p.heights[idx] = min(34, p.heights[idx] + amt) }
            }
            if lost > 0.4 {
                // Schnee fällt an der Fensterkante herunter
                let ex = job.dir > 0 ? p.frame.maxX : p.frame.minX
                for _ in 0..<min(10, Int(lost / 2) + 1) {
                    spawnClump(x: ex + rnd(-3, 3), y: p.frame.minY - rnd(0, 12),
                               vx: job.dir * rnd(40, 140), vy: rnd(-80, 0), r: rnd(1.4, 3))
                }
            }
        }
        shovelJob = (job.xr < -24 || job.xr > p.frame.width + 24) ? nil : job
    }

    // MARK: Zeichnen

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(dirtyRect)

        drawTopIce(ctx)
        for p in piles.values {
            drawPile(ctx, p)
            for ic in p.icicles where ic.col < p.count {
                drawIcicle(ctx, x: p.colX(ic.col), base: p.frame.minY, len: ic.len, w: ic.w)
            }
            for ic in p.bottomIcicles where ic.vis {
                drawIcicle(ctx, x: p.frame.minX + ic.x, base: p.frame.maxY, len: ic.len, w: ic.w)
            }
        }
        drawPile(ctx, ground)
        drawIce(ctx, ground)
        for f in falling { drawIcicle(ctx, x: f.x, base: f.y, len: f.len, w: f.w) }
        if let x = truckX { drawTruck(ctx, x: x) }

        // leichter Schatten, damit Flocken auch auf hellen Fenstern sichtbar sind
        for f in flakes {
            let r = f.r + 0.7
            ctx.addEllipse(in: CGRect(x: f.x - r, y: f.y - r, width: r * 2, height: r * 2))
        }
        ctx.setFillColor(CGColor(gray: 0.25, alpha: 0.22))
        ctx.fillPath()

        for f in flakes where !f.ice {
            ctx.addEllipse(in: CGRect(x: f.x - f.r, y: f.y - f.r, width: f.r * 2, height: f.r * 2))
        }
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.95))
        ctx.fillPath()
        for f in flakes where f.ice {
            ctx.addEllipse(in: CGRect(x: f.x - f.r, y: f.y - f.r, width: f.r * 2, height: f.r * 2))
        }
        ctx.setFillColor(CGColor(red: 0.7, green: 0.85, blue: 1, alpha: 0.95))
        ctx.fillPath()

        if let job = shovelJob, let p = piles[job.id] {
            drawShovel(ctx, at: P(p.frame.minX + job.xr, p.frame.minY - 10), dir: job.dir, alpha: 1)
        }

    }

    func drawTopIce(_ ctx: CGContext) {
        // dünne Frostkante unter der Menüleiste
        let grown = topIcicles.isEmpty ? 0 : topIcicles.reduce(0) { $0 + $1.len / $1.maxLen } / CGFloat(topIcicles.count)
        if grown > 0.02 {
            ctx.setFillColor(CGColor(red: 0.88, green: 0.95, blue: 1, alpha: 0.75 * grown))
            ctx.fill(CGRect(x: 0, y: topY, width: bounds.width, height: 2.5))
        }
        for ic in topIcicles { drawIcicle(ctx, x: ic.x, base: topY, len: ic.len, w: ic.w) }
    }

    func drawIcicle(_ ctx: CGContext, x: CGFloat, base: CGFloat, len: CGFloat, w: CGFloat) {
        if len < 1 { return }
        let ww = w * min(1, 0.4 + len / 20)
        let path = CGMutablePath()
        path.move(to: P(x - ww / 2, base))
        path.addLine(to: P(x + ww / 2, base))
        path.addQuadCurve(to: P(x + 0.5, base + len), control: P(x + ww * 0.25, base + len * 0.5))
        path.addQuadCurve(to: P(x - ww / 2, base), control: P(x - ww * 0.3, base + len * 0.45))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.setFillColor(CGColor(red: 0.84, green: 0.93, blue: 1, alpha: 0.88))
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(red: 0.5, green: 0.66, blue: 0.82, alpha: 0.9))
        ctx.setLineWidth(0.8)
        ctx.strokePath()
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
        ctx.setLineWidth(1)
        ctx.move(to: P(x - ww * 0.15, base + 1))
        ctx.addLine(to: P(x - ww * 0.05, base + len * 0.65))
        ctx.strokePath()
    }

    func drawShovel(_ ctx: CGContext, at pos: CGPoint, dir: CGFloat, alpha: CGFloat) {
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.translateBy(x: pos.x, y: pos.y)
        ctx.scaleBy(x: dir, y: 1)
        ctx.rotate(by: -.pi / 4)

        // Stiel
        ctx.setStrokeColor(CGColor(red: 0.55, green: 0.35, blue: 0.15, alpha: 1))
        ctx.setLineWidth(4)
        ctx.setLineCap(.round)
        ctx.move(to: P(0, -12))
        ctx.addLine(to: P(0, -62))
        ctx.strokePath()
        // Griff
        ctx.setFillColor(CGColor(gray: 0.15, alpha: 1))
        ctx.fill(CGRect(x: -8, y: -68, width: 16, height: 5))
        // Hülse
        ctx.fill(CGRect(x: -3, y: -18, width: 6, height: 8))
        // Schaufelblatt
        let blade = CGMutablePath()
        blade.move(to: P(-12, -12))
        blade.addLine(to: P(12, -12))
        blade.addLine(to: P(13, 8))
        blade.addQuadCurve(to: P(-13, 8), control: P(0, 15))
        blade.closeSubpath()
        ctx.addPath(blade)
        ctx.setFillColor(CGColor(red: 0.78, green: 0.81, blue: 0.86, alpha: 1))
        ctx.fillPath()
        ctx.addPath(blade)
        ctx.setStrokeColor(CGColor(gray: 0.3, alpha: 1))
        ctx.setLineWidth(1.5)
        ctx.strokePath()
        // etwas Schnee auf dem Blatt
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.95))
        ctx.fillEllipse(in: CGRect(x: -9, y: 0, width: 18, height: 8))
        ctx.restoreGState()
    }

    // bläuliche Eis-Haufen (oben auf dem Boden-Schnee)
    func drawIce(_ ctx: CGContext, _ p: Pile) {
        let n = p.count
        let base = p.frame.minY
        var i = 0
        while i < n {
            if p.ice[i] <= 0.35 { i += 1; continue }
            var j = i
            while j < n && p.ice[j] > 0.35 { j += 1 }
            let path = CGMutablePath()
            path.move(to: P(p.frame.minX + CGFloat(i) * BIN, base - p.heights[i]))
            for k in i..<j {
                let il = p.ice[max(i, k - 1)], ic = p.ice[k], ir = p.ice[min(j - 1, k + 1)]
                path.addLine(to: P(p.colX(k), base - p.heights[k] - (il + 2 * ic + ir) / 4))
            }
            path.addLine(to: P(p.frame.minX + CGFloat(j) * BIN, base - p.heights[j - 1]))
            for k in stride(from: j - 1, through: i, by: -1) {
                path.addLine(to: P(p.colX(k), base - p.heights[k]))
            }
            path.closeSubpath()
            ctx.addPath(path)
            ctx.setFillColor(CGColor(red: 0.72, green: 0.86, blue: 1, alpha: 0.95))
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor(CGColor(red: 0.42, green: 0.6, blue: 0.85, alpha: 0.9))
            ctx.setLineWidth(1)
            ctx.strokePath()
            i = j
        }
    }

    func drawPile(_ ctx: CGContext, _ p: Pile) {
        let n = p.count
        let base = p.frame.minY
        var i = 0
        while i < n {
            if !(p.visible[i] && p.heights[i] > 0.35) { i += 1; continue }
            var j = i
            while j < n && p.visible[j] && p.heights[j] > 0.35 { j += 1 }

            let path = CGMutablePath()
            let left = p.frame.minX + CGFloat(i) * BIN
            let right = p.frame.minX + CGFloat(j) * BIN
            path.move(to: P(left, base))
            path.addLine(to: P(left, base - p.heights[i] * 0.5))
            for k in i..<j {
                let hl = p.heights[max(i, k - 1)]
                let hc = p.heights[k]
                let hr = p.heights[min(j - 1, k + 1)]
                path.addLine(to: P(p.colX(k), base - (hl + 2 * hc + hr) / 4))
            }
            path.addLine(to: P(right, base - p.heights[j - 1] * 0.5))
            path.addLine(to: P(right, base))
            path.closeSubpath()

            ctx.addPath(path)
            ctx.setFillColor(snowFill)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor(snowEdge)
            ctx.setLineWidth(1)
            ctx.strokePath()
            i = j
        }
    }

    // Räumfahrzeug (LKW) mit Schneefräse vorne, fährt nach rechts und pustet den Schnee nach vorn
    func drawTruck(_ ctx: CGContext, x: CGFloat) {
        let g = bounds.height - 1
        let red = CGColor(red: 1.0, green: 0.55, blue: 0.05, alpha: 1)       // kommunal-orange
        let darkRed = CGColor(red: 0.78, green: 0.38, blue: 0.0, alpha: 1)
        let dark = CGColor(gray: 0.13, alpha: 1)

        // Fahrgestell
        ctx.setFillColor(dark)
        ctx.fill(CGRect(x: x - 124, y: g - 24, width: 130, height: 7))

        // Aufbau
        let body = CGPath(roundedRect: CGRect(x: x - 122, y: g - 48, width: 120, height: 26),
                          cornerWidth: 4, cornerHeight: 4, transform: nil)
        ctx.addPath(body)
        ctx.setFillColor(red)
        ctx.fillPath()
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.9))
        ctx.fill(CGRect(x: x - 118, y: g - 42, width: 60, height: 4))

        // Räder
        for wx in [x - 106, x - 76, x - 20] {
            ctx.setFillColor(dark)
            ctx.fillEllipse(in: CGRect(x: wx - 12, y: g - 24, width: 24, height: 24))
            ctx.setFillColor(CGColor(gray: 0.6, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: wx - 5, y: g - 17, width: 10, height: 10))
        }

        // Kabine
        let cab = CGMutablePath()
        cab.move(to: P(x - 104, g - 46))
        cab.addLine(to: P(x - 104, g - 84))
        cab.addLine(to: P(x - 60, g - 84))
        cab.addLine(to: P(x - 46, g - 46))
        cab.closeSubpath()
        ctx.addPath(cab)
        ctx.setFillColor(red)
        ctx.fillPath()
        ctx.addPath(cab)
        ctx.setStrokeColor(darkRed)
        ctx.setLineWidth(1.5)
        ctx.strokePath()
        let win = CGMutablePath()
        win.move(to: P(x - 98, g - 78))
        win.addLine(to: P(x - 63, g - 78))
        win.addLine(to: P(x - 53, g - 52))
        win.addLine(to: P(x - 98, g - 52))
        win.closeSubpath()
        ctx.addPath(win)
        ctx.setFillColor(CGColor(red: 0.7, green: 0.88, blue: 1, alpha: 1))
        ctx.fillPath()

        // Rundumleuchte
        let on = Int(time * 5) % 2 == 0
        ctx.setFillColor(CGColor(red: 1, green: on ? 0.75 : 0.45, blue: 0, alpha: on ? 0.45 : 0.15))
        ctx.fillEllipse(in: CGRect(x: x - 94, y: g - 100, width: 24, height: 24))
        ctx.setFillColor(CGColor(red: 1, green: on ? 0.85 : 0.5, blue: 0.1, alpha: 1))
        ctx.fill(CGRect(x: x - 87, y: g - 90, width: 10, height: 6))

        // Auswurfrohr (hinter dem Fräskopf)
        ctx.setLineCap(.butt)
        ctx.setStrokeColor(darkRed)
        ctx.setLineWidth(11)
        ctx.move(to: P(x + 16, g - 36))
        ctx.addLine(to: P(x + 16, g - 80))
        ctx.addQuadCurve(to: P(x + 36, g - 93), control: P(x + 16, g - 94))
        ctx.strokePath()
        ctx.setStrokeColor(red)
        ctx.setLineWidth(8)
        ctx.move(to: P(x + 16, g - 36))
        ctx.addLine(to: P(x + 16, g - 80))
        ctx.addQuadCurve(to: P(x + 36, g - 93), control: P(x + 16, g - 94))
        ctx.strokePath()
        // Auswurfklappe
        ctx.setStrokeColor(dark)
        ctx.setLineWidth(3)
        ctx.move(to: P(x + 33, g - 99))
        ctx.addLine(to: P(x + 42, g - 95))
        ctx.strokePath()

        // Fräskopf mit drehender Walze
        let housing = CGPath(roundedRect: CGRect(x: x - 2, y: g - 40, width: 44, height: 40),
                             cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.addPath(housing)
        ctx.setFillColor(red)
        ctx.fillPath()
        ctx.addPath(housing)
        ctx.setStrokeColor(darkRed)
        ctx.setLineWidth(1.5)
        ctx.strokePath()
        let mouth = CGRect(x: x + 14, y: g - 34, width: 26, height: 30)
        ctx.setFillColor(CGColor(gray: 0.12, alpha: 1))
        ctx.fill(mouth)
        ctx.saveGState()
        ctx.clip(to: mouth)
        ctx.setStrokeColor(CGColor(red: 0.95, green: 0.8, blue: 0.2, alpha: 1))
        ctx.setLineWidth(3)
        let c = P(mouth.midX, mouth.midY)
        let rot = time * 14
        for k in 0..<4 {
            let ang = rot + CGFloat(k) * .pi / 2
            ctx.move(to: c)
            ctx.addLine(to: P(c.x + cos(ang) * 18, c.y + sin(ang) * 18))
        }
        ctx.strokePath()
        ctx.restoreGState()
        ctx.setFillColor(CGColor(gray: 0.6, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6))
    }
}

// MARK: - Fenster, das macOS nicht unter die Menüleiste schiebt

final class OverlayWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var view: SnowView!
    var statusItem: NSStatusItem!
    var timer: Timer?
    var last = CACurrentMediaTime()
    var pauseItem: NSMenuItem!
    var autoItem: NSMenuItem!
    var intensityItems: [NSMenuItem] = []
    var shovelItems: [NSMenuItem] = []
    var truckItems: [NSMenuItem] = []

    func intervalMenu(title: String, selected: Int, items: inout [NSMenuItem], action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for m in [1, 2, 3, 5, 10, 15] {
            let it = NSMenuItem(title: "\(m) Minute\(m == 1 ? "" : "n")", action: action, keyEquivalent: "")
            it.target = self
            it.tag = m
            it.state = m == selected ? .on : .off
            sub.addItem(it)
            items.append(it)
        }
        item.submenu = sub
        return item
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)   // kein Dock-Symbol

        let screen = NSScreen.screens.first!
        window = OverlayWindow(contentRect: screen.frame, styleMask: .borderless,
                          backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true        // Klicks gehen durch den Schnee hindurch
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        view = SnowView(frame: NSRect(origin: .zero, size: screen.frame.size))
        window.contentView = view
        window.setFrame(screen.frame, display: true)
        view.frame = NSRect(origin: .zero, size: screen.frame.size)
        view.topY = menuBarHeight(screen)
        view.resetAll()
        window.orderFrontRegardless()

        buildMenu()

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)

        let t = Timer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(tick),
                      userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @objc func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.05, now - last))
        last = now
        view.step(dt)
    }

    @objc func screensChanged() {
        guard let screen = NSScreen.screens.first else { return }
        window.setFrame(screen.frame, display: true)
        view.frame = NSRect(origin: .zero, size: screen.frame.size)
        view.topY = menuBarHeight(screen)
        view.resetAll()
    }

    func menuBarHeight(_ screen: NSScreen) -> CGFloat {
        // Menüleiste wird ignoriert (ist ausgeblendet): Eiszapfen hängen am oberen Bildschirmrand
        return 0
    }

    func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "❄️"

        let menu = NSMenu()

        pauseItem = NSMenuItem(title: "Schneefall pausieren", action: #selector(togglePause), keyEquivalent: "")
        pauseItem.target = self
        menu.addItem(pauseItem)

        let strength = NSMenuItem(title: "Stärke", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (title, value) in [("Leicht", 0.5), ("Normal", 1.0), ("Schneesturm", 2.2)] {
            let it = NSMenuItem(title: title, action: #selector(setIntensity(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = value
            it.state = value == 1.0 ? .on : .off
            sub.addItem(it)
            intensityItems.append(it)
        }
        strength.submenu = sub
        menu.addItem(strength)

        menu.addItem(.separator())

        let truck = NSMenuItem(title: "Schneefräse losschicken", action: #selector(sendTruck), keyEquivalent: "")
        truck.target = self
        menu.addItem(truck)

        let shovel = NSMenuItem(title: "Schneeschaufel losschicken", action: #selector(sendShovel), keyEquivalent: "")
        shovel.target = self
        menu.addItem(shovel)

        autoItem = NSMenuItem(title: "Automatisch räumen", action: #selector(toggleAuto), keyEquivalent: "")
        autoItem.target = self
        autoItem.state = .on
        menu.addItem(autoItem)

        let now = NSMenuItem(title: "Jetzt alles räumen", action: #selector(cleanNow), keyEquivalent: "")
        now.target = self
        menu.addItem(now)

        menu.addItem(intervalMenu(title: "Schaufel alle …", selected: 3, items: &shovelItems,
                                  action: #selector(setShovelInterval(_:))))
        menu.addItem(intervalMenu(title: "Schneefräse alle …", selected: 5, items: &truckItems,
                                  action: #selector(setTruckInterval(_:))))

        let melt = NSMenuItem(title: "Allen Schnee schmelzen", action: #selector(melt), keyEquivalent: "")
        melt.target = self
        menu.addItem(melt)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)

        statusItem.menu = menu
    }

    @objc func togglePause() {
        view.snowing.toggle()
        pauseItem.title = view.snowing ? "Schneefall pausieren" : "Schneefall fortsetzen"
    }

    @objc func setIntensity(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? Double else { return }
        view.intensity = CGFloat(v)
        for it in intensityItems { it.state = (it == sender) ? .on : .off }
    }

    @objc func sendTruck() { view.startTruck() }
    @objc func cleanNow() { view.cleanNow() }
    @objc func setShovelInterval(_ sender: NSMenuItem) {
        view.shovelInterval = CGFloat(sender.tag * 60)
        view.shovelTimer = 0
        for it in shovelItems { it.state = (it == sender) ? .on : .off }
    }
    @objc func setTruckInterval(_ sender: NSMenuItem) {
        view.truckInterval = CGFloat(sender.tag * 60)
        view.truckTimer = 0
        for it in truckItems { it.state = (it == sender) ? .on : .off }
    }
    @objc func sendShovel() { if view.shovelJob == nil { view.startShovel(minAvg: 0.5) } }

    @objc func toggleAuto() {
        view.autoPlow.toggle()
        autoItem.state = view.autoPlow ? .on : .off
    }

    @objc func melt() { view.meltAll() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
