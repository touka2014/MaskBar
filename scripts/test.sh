#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"

# Keep SwiftPM's flat localization bundles in tests and in the packaged app.
args=(--build-system native --enable-swift-testing --disable-xctest)
clt=/Library/Developer/CommandLineTools
frameworks="$clt/Library/Developer/Frameworks"
if [[ "${DEVELOPER_DIR:-$(xcode-select -p)}" == "$clt"(|/) && -d "$frameworks/Testing.framework" ]]; then
    # SwiftPM compiles the generated test runner separately from the test target.
    args+=(-Xswiftc -F -Xswiftc "$frameworks")
fi
report=$(mktemp -d)
trap 'rm -rf -- "$report"' EXIT
swift test "${args[@]}" --xunit-output "$report/results.xml"
python3 -B - "$report" <<'PY'
import sys
from pathlib import Path
from xml.etree import ElementTree

tests = {(case.get("classname", ""), case.get("name")) for file in Path(sys.argv[1]).glob("*.xml")
         for case in ElementTree.parse(file).iter("testcase") if case.find("skipped") is None}
if len(tests) < 50 or sum("RegressionProperties" in suite for suite, _ in tests) < 22:
    sys.exit("Incomplete Swift Testing run. Check the selected Swift toolchain.")
PY

swift -e 'import AppKit; if NSScreen.screens.isEmpty { print("Overlay tests require a WindowServer display"); exit(1) }'
swift run --build-system native MaskBar --check-overlay
swift run --build-system native MaskBar --check-localization
