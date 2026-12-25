import Foundation

/// Preserve the composited background and repair only detected text strokes.
/// A robust perimeter surface supplies text contrast estimates and initial fill.
public enum BackgroundReconstruction {
    public struct Result: Sendable {
        public let rgba: [UInt8]
        public let lightText: Bool
    }

    /// One sample for one active target. Even a one-byte change, a new row
    /// stride, or a different display scale requires a full reconstruction.
    public struct Cache: Sendable {
        private var last: (pixels: [UInt8], width: Int, scale: Double, output: Result)?
        public init() {}

        public mutating func reconstruct(rgba: [UInt8], width: Int, height: Int, scale: Double) -> Result? {
            guard valid(rgba.count, width, height, scale) else { return nil }
            if let last, last.width == width, last.scale == scale, last.pixels.count == rgba.count,
               last.pixels.withUnsafeBytes({ lhs in
                   rgba.withUnsafeBytes { rhs in memcmp(lhs.baseAddress!, rhs.baseAddress!, rgba.count) == 0 }
               }) {
                return last.output // height is determined by byte count and width
            }
            let output = render(rgba: rgba, width: width, height: height, scale: scale)
            last = (rgba, width, scale, output)
            return output
        }
    }

    private static func valid(_ count: Int, _ width: Int, _ height: Int, _ scale: Double) -> Bool {
        (12...3000).contains(width) && (12...256).contains(height) &&
            count == width * height * 4 && scale > 0 && scale <= 8
    }

    public static func reconstruct(rgba: [UInt8], width: Int, height: Int, scale: Double) -> Result? {
        guard valid(rgba.count, width, height, scale) else { return nil }
        return render(rgba: rgba, width: width, height: height, scale: scale)
    }

    private static func render(rgba: [UInt8], width: Int, height: Int, scale: Double) -> Result {
        let band = min(max(3, Int((2 * scale).rounded())), min(width, height) / 4)
        // Medians reject isolated noise in the blank padding without blurring
        // together vertical rows, retaining the menu bar's top/bottom shading.
        func median(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            return sorted[sorted.count / 2]
        }
        func channel(_ x: Int, _ y: Int, _ c: Int) -> Double { Double(rgba[(y * width + x) * 4 + c]) }
        var left = [[Double]](), right = [[Double]](), top = [[Double]](), bottom = [[Double]]()
        for y in 0..<height {
            left.append((0..<3).map { c in median((0..<band).map { channel($0, y, c) }) })
            right.append((0..<3).map { c in median((width-band..<width).map { channel($0, y, c) }) })
        }
        for x in 0..<width {
            top.append((0..<3).map { c in median((0..<band).map { channel(x, $0, c) }) })
            bottom.append((0..<3).map { c in median((height-band..<height).map { channel(x, $0, c) }) })
        }
        // A manually calibrated crop can intersect a glyph or its shadow. Fit
        // each edge robustly so isolated strokes don't stretch into long bands.
        // Theil–Sen slopes tolerate outliers without flattening a normal gradient.
        func removeInk(_ edge: [[Double]]) -> [[Double]] {
            let count = edge.count
            let indices = (0..<min(24, count)).map { $0 * (count-1) / (min(24, count)-1) }
            var slope = [Double](), intercept = [Double]()
            for c in 0..<3 {
                var slopes = [Double]()
                for i in 0..<indices.count {
                    for j in i+1..<indices.count {
                        let a = indices[i], b = indices[j]
                        slopes.append((edge[b][c] - edge[a][c]) / Double(b-a))
                    }
                }
                let s = median(slopes)
                slope.append(s)
                intercept.append(median((0..<count).map { edge[$0][c] - s * Double($0) }))
            }
            return (0..<count).map { index in
                let prediction = (0..<3).map { min(255, max(0, intercept[$0] + slope[$0] * Double(index))) }
                return (0..<3).contains(where: { abs(edge[index][$0] - prediction[$0]) > 24 }) ? prediction : edge[index]
            }
        }
        left = removeInk(left)
        right = removeInk(right)
        top = removeInk(top)
        bottom = removeInk(bottom)
        // Band medians describe pixels INSIDE the crop, not the actual boundary.
        // Correct each edge with its outermost pixel when it agrees with the
        // robust estimate; otherwise a glyph touching a manual crop is rejected.
        func anchor(_ edge: [[Double]], pixel: (Int, Int) -> Double) -> [[Double]] {
            edge.enumerated().map { index, estimate in
                let actual = (0..<3).map { pixel(index, $0) }
                return zip(actual, estimate).allSatisfy { abs($0-$1) <= 18 } ? actual : estimate
            }
        }
        left = anchor(left) { channel(0, $0, $1) }
        right = anchor(right) { channel(width-1, $0, $1) }
        top = anchor(top) { channel($0, 0, $1) }
        bottom = anchor(bottom) { channel($0, height-1, $1) }
        // A Coons patch only meets all four edges when they share their corners.
        // The former independent band medians violated that constraint.
        let corners = (0..<4).map { corner in
            (0..<3).map { c in
                let side = corner % 2 == 0 ? left : right
                let row = corner < 2 ? top : bottom
                return (side[corner < 2 ? 0 : height-1][c] + row[corner % 2 == 0 ? 0 : width-1][c]) / 2
            }
        }
        left[0] = corners[0]; top[0] = corners[0]
        right[0] = corners[1]; top[width-1] = corners[1]
        left[height-1] = corners[2]; bottom[0] = corners[2]
        right[height-1] = corners[3]; bottom[width-1] = corners[3]
        var output = [UInt8](repeating: 255, count: rgba.count)
        var darkInk = 0.0, lightInk = 0.0, averageLuminance = 0.0
        for y in 0..<height {
            let v = Double(y) / Double(height - 1)
            for x in 0..<width {
                let u = Double(x) / Double(width - 1)
                let offset = (y * width + x) * 4
                for c in 0..<3 {
                    let horizontal = (1-u) * left[y][c] + u * right[y][c]
                    let vertical = (1-v) * top[x][c] + v * bottom[x][c]
                    let bilinear = (1-u)*(1-v)*corners[0][c] + u*(1-v)*corners[1][c]
                        + (1-u)*v*corners[2][c] + u*v*corners[3][c]
                    output[offset+c] = UInt8(min(255, max(0, horizontal + vertical - bilinear)).rounded())
                }
                // Preserve the real texture in the blank 2pt rim, easing it into
                // the reconstruction. Never blend alpha or the interior glyphs.
                let distance = Double(min(x, width-1-x, y, height-1-y))
                let rim = max(1, 2 * scale)
                if distance < rim,
                   (0..<3).allSatisfy({ abs(channel(x, y, $0) - Double(output[offset+$0])) <= 18 }) {
                    let t = distance / rim
                    let weight = 1 - t*t*(3-2*t)
                    for c in 0..<3 {
                        output[offset+c] = UInt8((Double(output[offset+c]) * (1-weight) + channel(x, y, c) * weight).rounded())
                    }
                }
                let estimated = 0.2126 * Double(output[offset]) + 0.7152 * Double(output[offset+1]) + 0.0722 * Double(output[offset+2])
                averageLuminance += estimated
                if x > band * 4 && x < width - band * 4 && y > band * 3 && y < height - band * 3 {
                    let original = 0.2126 * channel(x, y, 0) + 0.7152 * channel(x, y, 1) + 0.0722 * channel(x, y, 2)
                    let delta = original - estimated
                    if delta > 45 { lightInk += delta }
                    if delta < -45 { darkInk -= delta }
                }
            }
        }
        let useLight = max(lightInk, darkInk) > 500
            ? lightInk > darkInk
            : averageLuminance / Double(width * height) < 140
        return Result(rgba: repairInk(original: rgba, estimate: output, width: width, height: height,
                                      scale: scale, lightText: useLight), lightText: useLight)
    }

    private static func repairInk(original: [UInt8], estimate: [UInt8], width: Int, height: Int,
                                  scale: Double, lightText: Bool) -> [UInt8] {
        var strokes = [Int]()
        for i in 0..<width*height {
            let p = i*4
            let luminance = 0.2126*Double(original[p]) + 0.7152*Double(original[p+1]) + 0.0722*Double(original[p+2])
            let background = 0.2126*Double(estimate[p]) + 0.7152*Double(estimate[p+1]) + 0.0722*Double(estimate[p+2])
            let contrast = lightText ? luminance-background : background-luminance
            let chroma = Int(max(original[p], original[p+1], original[p+2])) - Int(min(original[p], original[p+1], original[p+2]))
            // Native menu ink is neutral black/white. Avoid interpreting a
            // saturated wallpaper curve as ink just because it is darker.
            if contrast > 24 && (chroma < 38 || contrast > 90) { strokes.append(i) }
        }
        // Include antialiasing and the small shadow around strongly detected ink.
        let radius = max(1, Int(ceil(scale)))
        var mask = [Bool](repeating: false, count: width*height)
        for i in strokes {
            let x = i % width, y = i / width
            for yy in max(0,y-radius)...min(height-1,y+radius) {
                for xx in max(0,x-radius)...min(width-1,x+radius) { mask[yy*width+xx] = true }
            }
        }
        let unknown = mask.indices.filter { mask[$0] }
        func rgb(_ bytes: [UInt8], at i: Int) -> SIMD4<Double> {
            let p = 4*i
            return SIMD4(Double(bytes[p]), Double(bytes[p+1]), Double(bytes[p+2]), 0)
        }
        var values = mask.indices.map { rgb(mask[$0] ? estimate : original, at: $0) }
        // Each missing neighbour is the fixed estimated colour at the boundary.
        // Store those samples after the image so the inner solver needs no bounds branches.
        let neighbours = unknown.map { i -> (Int, Int, Int, Int) in
            let x = i % width, y = i / width
            let edge = values.count
            if x == 0 || y == 0 || x+1 == width || y+1 == height { values.append(values[i]) }
            return (x > 0 ? i-1 : edge, x+1 < width ? i+1 : edge,
                    y > 0 ? i-width : edge, y+1 < height ? i+width : edge)
        }
        // Harmonic inpainting: surrounding unmasked pixels remain fixed. It
        // repairs small glyph-shaped holes instead of flattening the whole name
        // rectangle, retaining wallpaper curves and exact untouched boundaries.
        for _ in 0..<180 {
            var maximumChange = 0.0
            for k in unknown.indices {
                let i = unknown[k], (a,b,c,d) = neighbours[k]
                let next = (values[a] + values[b] + values[c] + values[d]) * 0.25
                let delta = next - values[i]
                maximumChange = max(maximumChange, abs(delta.x), abs(delta.y), abs(delta.z))
                values[i] = next
            }
            if maximumChange < 0.035 { break }
        }
        var result = original
        for i in unknown {
            for c in 0..<3 { result[i*4+c] = UInt8(min(255, max(0, values[i][c])).rounded()) }
        }
        for i in 0..<width*height { result[i*4+3] = 255 }
        return result
    }
}
