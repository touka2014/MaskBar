#!/bin/zsh
# Compare every output byte with a separately compiled, pre-optimization oracle.
set -euo pipefail
cd "${0:A:h:h}"
dir=$(mktemp -d)
trap 'rm -rf -- "$dir"' EXIT
file=Sources/MaskBarCore/BackgroundReconstruction.swift
git show "${1:-main}:$file" | sed 's/BackgroundReconstruction/ReferenceReconstruction/g' > "$dir/Reference.swift"
cat > "$dir/main.swift" <<'SWIFT'
import Foundation

var seed: UInt64 = 0x1c016
func next(_ n: Int) -> Int {
    seed = seed &* 6364136223846793005 &+ 1
    return Int(seed >> 32) % n
}
var cache = BackgroundReconstruction.Cache()
for i in 0..<256 {
    let width = i.isMultiple(of: 8) ? 124 : 12 + next(108)
    let height = i.isMultiple(of: 8) ? 66 : 12 + next(56)
    let scale = [0.5, 1, 1.5, 2, 3, 8][i%6]
    var input = [UInt8](repeating: 255, count: width*height*4)
    let stroke = next(width)
    for y in 0..<height {
        for x in 0..<width {
            let texture = 24 + next(7) + x/4 + y/6
            for c in 0..<3 {
                let v = abs(x-stroke) <= 1 ? 241 : texture+c
                input[(y*width+x)*4+c] = UInt8(i%5 == 0 ? next(256) : i%2 == 0 ? 255-v : v)
            }
        }
    }
    let expected = ReferenceReconstruction.reconstruct(rgba:input, width:width, height:height, scale:scale)!
    for _ in 0..<2 {
        let actual = cache.reconstruct(rgba:input, width:width, height:height, scale:scale)!
        precondition(expected.lightText == actual.lightText && expected.rgba == actual.rgba, "case \(i)")
    }
}
print("256 generated crops × cold and reused frames: exact match")
SWIFT
swiftc -O -whole-module-optimization "$dir"/{main,Reference}.swift "$file" -o "$dir/check"
"$dir/check"
