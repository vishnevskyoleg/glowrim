import AppKit
import Metal
import QuartzCore

// Замер скорости и памяти без окон на экране: гирлянда строится для искусственных экранов, слои рисует CARenderer
// в текстуру внутри этого процесса. Это не WindowServer: числа годятся для сравнения двух версий кода между собой.
// Часы программы подменены (perf.sh), поэтому кадры двух версий можно сравнить пиксель в пиксель.
var perfClock: CFTimeInterval = 1000
func perfNow() -> CFTimeInterval { perfClock }

func fakeDisplay(_ i: Int, _ size: CGSize, _ scale: CGFloat) -> DisplayInfo {
    let f = CGRect(x: CGFloat(i) * size.width, y: 0, width: size.width, height: size.height)
    return DisplayInfo(id: "perf-\(i)", frame: f, visibleFrame: CGRect(x: f.minX, y: 0, width: f.width, height: f.height - 24), scale: scale,
                       isMain: i == 0, colorSpace: NSScreen.screens.first?.colorSpace?.cgColorSpace)
}

func footprintMB() -> Double {
    var i = task_vm_info_data_t()
    var n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &i) { p in p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
    return Double(i.phys_footprint) / 1048576
}
func cpuNow() -> Double { var t = timespec(); clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &t); return Double(t.tv_sec) + Double(t.tv_nsec) / 1e9 }
func layerCount(_ l: CALayer) -> Int { 1 + (l.sublayers ?? []).reduce(0) { $0 + layerCount($1) } }

/// Все экраны рядом в одной текстуре: одна гирлянда на экран, один рендер, общие картинки видны как общие.
final class Stage {
    let host = CALayer(), tex: MTLTexture, r: CARenderer, q: MTLCommandQueue
    init(_ gs: [ScreenGarland], _ ds: [DisplayInfo], _ q: MTLCommandQueue) {
        self.q = q
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        let scale = ds[0].scale, all = ds.reduce(CGRect.null) { $0.union($1.frame) }
        let px = CGSize(width: all.width * scale, height: all.height * scale)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Int(px.width), height: Int(px.height), mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        tex = q.device.makeTexture(descriptor: d)!
        r = CARenderer(mtlTexture: tex, options: [kCARendererMetalCommandQueue as String: q,
                                                  kCARendererColorSpace as String: NSScreen.screens.first?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!])
        host.frame = CGRect(origin: .zero, size: px)
        host.backgroundColor = CGColor(srgbRed: 0.35, green: 0.4, blue: 0.5, alpha: 1)
        let space = CALayer(); space.anchorPoint = .zero; space.position = .zero
        space.bounds = CGRect(origin: .zero, size: all.size); space.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        host.addSublayer(space)
        for p in gs.flatMap(\.panels) {
            let l = p.contentView!.layer!, f = p.frame
            p.contentView!.layer = CALayer()
            l.removeFromSuperlayer(); l.anchorPoint = .zero
            l.position = CGPoint(x: f.minX - all.minX, y: f.minY - all.minY); l.bounds = CGRect(origin: .zero, size: f.size)
            space.addSublayer(l)
        }
        r.layer = host; r.bounds = host.frame
    }
    /// Возвращает время GPU на кадр, с, и площадь перерисовки в пикселях.
    func draw() -> (Double, Double) {
        let a = q.makeCommandBuffer()!; a.commit()
        r.beginFrame(atTime: perfNow(), timeStamp: nil)
        let u = r.updateBounds(); r.addUpdate(u); r.render(); r.endFrame()
        let b = q.makeCommandBuffer()!; b.commit(); b.waitUntilCompleted()
        return (max(0, b.gpuStartTime - a.gpuEndTime), u.isInfinite || u.isNull ? 0 : Double(u.width * u.height))
    }
    func png(_ url: URL) {
        let w = tex.width, h = tex.height; var buf = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&buf, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        // CARenderer считает строки снизу вверх
        for y in 0..<(h / 2) { for x in 0..<(w * 4) { buf.swapAt(y * w * 4 + x, (h - 1 - y) * w * 4 + x) } }
        let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                          provider: CGDataProvider(data: Data(buf) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        try! NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: url)
    }
}

@MainActor func perf() {
    let a = CommandLine.arguments
    func opt(_ k: String, _ d: String) -> String { a.firstIndex(of: "--" + k).map { a[$0 + 1] } ?? d }
    let n = Int(opt("screens", "1"))!, scale = CGFloat(Double(opt("scale", "2"))!), model = opt("model", "fir")
    let modes = opt("modes", "1").split(separator: ",").compactMap { BlinkMode(rawValue: Int($0)!) }
    let px = CGSize(width: 3840, height: 2160), size = CGSize(width: px.width / scale, height: px.height / scale)
    let out = a.firstIndex(of: "--png").map { URL(fileURLWithPath: a[$0 + 1]) }
    let q = MTLCreateSystemDefaultDevice()!.makeCommandQueue()!
    let settings = Settings(), assets = Assets()
    let fakes = (0..<n).map { fakeDisplay($0, size, scale) }
    func build(_ m: String) -> [ScreenGarland] {
        let p = assets.pieces(for: m)
        return fakes.enumerated().map { ScreenGarland(display: $1, dock: opt("dock", "0") == "1" ? DockInfo(side: 0, length: size.width * 0.5) : DockInfo(), pieces: p, settings: settings,
                                                               lightBackdrop: opt("light", "0") == "1", hostsSign: false, seed: $0) }
    }
    let m0 = footprintMB(), c0 = cpuNow(), w0 = CACurrentMediaTime()
    var gs: [ScreenGarland] = []
    autoreleasepool { gs = build(model) }
    let buildMs = (cpuNow() - c0) * 1000, wallMs = (CACurrentMediaTime() - w0) * 1000
    // один проход главного цикла, как в программе после сборки: отложенное освобождение успевает сработать
    LightDriver.shared.paused = true
    RunLoop.main.run(until: Date().addingTimeInterval(0.3)); CATransaction.flush()
    let m1 = footprintMB()
    var seen = Set<ObjectIdentifier>(), bytes = 0
    func count(_ l: CALayer) {
        if let c = l.contents, CFGetTypeID(c as CFTypeRef) == CGImage.typeID, seen.insert(ObjectIdentifier(c as AnyObject)).inserted {
            let i = c as! CGImage; bytes += i.width * i.height * 4
        }
        l.sublayers?.forEach(count)
    }
    gs.forEach { $0.panels.forEach { count($0.contentView!.layer!) } }
    let stages = [Stage(gs, fakes, q)]
    if opt("nolights", "0") == "1" { CATransaction.setDisableActions(true); gs.forEach { $0.lightHolders.forEach { $0.isHidden = true } } }
    let mTex = footprintMB()
    print(String(format: "%@ ×%d @%gx: сборка %.0f мс CPU (%.0f мс по часам), память после сборки +%.0f МБ, слоев %d, огней %d, окон %d; в слоях %d разных картинок, %.1f МБ", model, n, scale, buildMs, wallMs, m1 - m0,
                 stages.reduce(0) { $0 + layerCount($1.host) }, gs.reduce(0) { $0 + $1.units.count }, gs.reduce(0) { $0 + $1.panels.count }, seen.count, Double(bytes) / 1048576))
    for (mi, mode) in modes.enumerated() {
        let cs = cpuNow()
        for g in gs {
            Blink.apply(key: g, mode: mode, speed: .normal, units: g.units, glows: g.glowBuckets, perimeter: g.perimeter, eco: opt("eco", "0") == "1",
                        reduceMotion: false, ignite: false)
        }
        let setMs = (cpuNow() - cs) * 1000
        LightDriver.shared.paused = true; LightDriver.shared.paused = false     // свой таймер стенду не мешает: цикл событий не крутится
        for s in stages { _ = s.draw() }
        var tick = 0.0, commit = 0.0, gpu = 0.0, area = 0.0; let frames = Int(opt("frames", "150"))!
        for _ in 0..<frames {
            perfClock += 1.0 / 15
            autoreleasepool {
                let t0 = cpuNow(); LightDriver.shared.tick(); let t1 = cpuNow(); CATransaction.flush(); commit += cpuNow() - t1; tick += t1 - t0
                if opt("nodraw", "0") != "1" { for s in stages { let r = s.draw(); gpu += r.0; area += r.1 } }
            }
        }
        let f = Double(frames)
        print(String(format: "  режим %d: смена %.0f мс CPU; на такт: расчет %.3f мс, передача %.3f мс, GPU %.2f мс, область %.2f Мпикс; память с картинками +%.0f МБ, из них GPU %.0f МБ без кадра",
                     mode.rawValue, setMs, tick / f * 1000, commit / f * 1000, gpu / f * 1000, area / f / 1e6, footprintMB() - mTex + m1 - m0,
                     Double(q.device.currentAllocatedSize - stages.reduce(0) { $0 + $1.tex.allocatedSize }) / 1048576))
        if let out { stages[0].png(out.appendingPathComponent("\(model)-\(Int(scale))x-dock\(opt("dock", "0"))-mode\(mi)-\(mode.rawValue).png")) }
    }
    if let h = Double(opt("hold", "0")), h > 0 { print("  пауза, процесс \(getpid())"); fflush(stdout); Thread.sleep(forTimeInterval: h) }   // для vmmap и footprint
    if let c = Int(opt("cycles", "0")), c > 0 {
        gs.forEach { LightDriver.shared.remove(key: $0); $0.close() }
        for s in stages { s.r.layer = nil; s.host.sublayers = nil }
        gs = []
        let list = assets.models.map(\.id); var line = "  смена модели, память, МБ:"
        for i in 0..<c {
            autoreleasepool {
                let g = build(list[i % list.count])
                g.forEach { Blink.apply(key: $0, mode: .twinkle, speed: .normal, units: $0.units, glows: $0.glowBuckets, perimeter: $0.perimeter, eco: false, reduceMotion: false, ignite: false) }
                CATransaction.flush(); g.forEach { LightDriver.shared.remove(key: $0); $0.close() }
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            if (i + 1) % list.count == 0 { line += String(format: " %.0f", footprintMB()) }
        }
        print(line + "; окон в списке приложения \(NSApp.windows.count)")
    }
}
MainActor.assumeIsolated { NSApplication.shared.setActivationPolicy(.prohibited); perf() }
