import Foundation

@main enum Benchmark {
    @inline(never) static func measure(_ label: String, _ n: Int, _ work: (Int) -> Int) {
        var check = 0
        var samples: [Double] = []
        for round in 0...7 {
            let start = DispatchTime.now().uptimeNanoseconds
            for i in 0..<n { check &+= work(i) }
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            if round > 0 { samples.append(Double(elapsed) / Double(n)) }
        }
        print(label, n, check, samples.sorted()[3], samples.map { String($0) }.joined(separator: ","))
    }

    static func main() {
        for count in [1, 300, 3000, 10000] {
            var settings = OverlaySettings()
            let rules = (0..<count).map { AliasRule(bundleIdentifier: "org.example.editor.\($0)", applicationName: "Editor", alias: "Notes\($0)") }
            settings.rules = rules
            settings = settings.normalized()
            let ids = rules.map(\.id) + ["org.example.missing"]
            measure("lookup-\(count)", max(500, 2000000 / max(100, count))) { i in
                let id = ids[(17 * i + count / 2) % ids.count]
                guard case .masked(let name) = settings.mask(for: id) else { return -1 }
                return name.utf8.count
            }
            measure("edit-\(count)", max(20, 30000 / max(100, count))) { i in
                let last = settings
                let index = (17 * i + count / 2) % count
                let id = ids[index]
                #if REUSE
                settings.editRule(id, alias: "Notes\(i)")
                #else
                let row = settings.rules.firstIndex { $0.id == id }!
                settings.rules[row].alias = "Notes\(i)"
                #endif
                settings = settings.normalized(previous: last)
                return settings.rules[index].alias.utf8.count
            }
        }
        // Fresh, independently allocated buffers. A moving pixel must defeat reuse.
        let w = 124, h = 66
        func frame(_ step: Int) -> [UInt8] {
            var pixels = [UInt8](repeating: 255, count: w*h*4)
            for y in 0..<h {
                for x in 0..<w {
                    let value: UInt8 = (23...40).contains(y) && (24...99).contains(x) && x%9 < 4 ? 0 : UInt8(180 + x/5 + y/5)
                    for c in 0...2 { pixels[4*(y*w+x)+c] = value }
                }
            }
            pixels[0] &+= UInt8(step)
            return pixels
        }
        for changing in [false,true] {
            let frames = (0..<16).map { frame(changing ? $0 : 0) }
            #if REUSE
            var cache = BackgroundReconstruction.Cache()
            #endif
            measure(changing ? "changed" : "steady", 32) { i in
                let input = frames[i % frames.count]
                #if REUSE
                let result = cache.reconstruct(rgba: input, width: w, height: h, scale: 2)!
                #else
                let result = BackgroundReconstruction.reconstruct(rgba: input, width: w, height: h, scale: 2)!
                #endif
                return Int(result.rgba[0]) + Int(result.rgba[i * 4]) + (result.lightText ? 1 : 0)
            }
        }
    }
}
