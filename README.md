<div align="center">

<img src="./Resources/MaskBarIcon.png" width="80" height="80" alt="MaskBar">

# MaskBar

**Hide or replace the active app’s name in the macOS menu bar.**

MaskBar draws over the bold name next to the Apple menu. Give each app an alias, leave its name blank, or keep the original. A click still opens the app’s own menu.

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-24292F?style=flat-square)](#get-started)
[![Universal](https://img.shields.io/badge/Universal-Apple%20silicon%20%2B%20Intel-0071E3?style=flat-square)](#download-and-verify)
[![Swift 6](https://img.shields.io/badge/Swift-6-E34F26?style=flat-square)](#development)
[![Source version](https://img.shields.io/badge/source-v0.6.0-16A34A?style=flat-square)](./CHANGELOG.md)
[![macOS CI](https://img.shields.io/badge/CI-GitHub%20Actions-2563EB?style=flat-square)](./.github/workflows/ci.yml)
[![MIT License](https://img.shields.io/badge/license-MIT-28734B?style=flat-square)](./LICENSE)

[简体中文](./README.zh-CN.md) · [Why MaskBar](#why-maskbar) · [Get Started](#get-started) · [App Rules](#defaults-and-app-rules) · [Limitations](#scope-and-limitations) · [How It Works](#how-it-works) · [Development](#development)

</div>

---

**[Download and verify](#download-and-verify)** · [First public release · v0.6.0 — Silhouette](./CHANGELOG.md)

<div align="center">
<table>
  <tr><th>Before</th><td><img src="./docs/images/en-original.png" width="534" alt="Studio Editor beside the Apple menu, followed by File and Edit"></td></tr>
  <tr><th>Alias</th><td><img src="./docs/images/en-alias.png" width="534" alt="Draft replaces Studio Editor. File and Edit stay in place."></td></tr>
  <tr><th>Blank</th><td><img src="./docs/images/en-blank.png" width="534" alt="The app name is hidden. The space before File is empty."></td></tr>
</table>
<p>These screenshots show the same demo app, Studio Editor. The File and Edit menus stay in place.</p>
</div>

<p align="center">
  <img src="./docs/images/en-settings.png" width="800" alt="MaskBar’s Mask &amp; Style pane with Draft in Live Preview, Auto Blend selected and masking limited to configured apps">
</p>

**[Try it with TextEdit](#try-it-with-textedit)** using manual placement and a solid color. This works without Accessibility or Screen Recording access.

---

## Why MaskBar?

When you record a tutorial or share a screenshot, you may want to show **File** and **Edit** without revealing the app you used. MaskBar covers the name while leaving the menus where viewers expect them.

MaskBar runs locally with no third-party app dependencies, network requests or telemetry. Choose English, Simplified Chinese, Japanese or Korean in **General**.

---

## Get Started

Requires **macOS 14 Sonoma or later** on Apple silicon or Intel. No separate Swift runtime is required for the prebuilt app.

### Download and verify

1. Download `MaskBar-macOS-universal.zip` and `SHA256SUMS.txt` from the same [GitHub release](https://github.com/touka2014/MaskBar/releases). If the files aren’t available yet, [build from source](#development).
2. Verify **both files**. The command on the GitHub release page checks the source commit and tag. The first example below checks the tag without pinning a commit.
3. Unzip the archive, drag `MaskBar.app` to **Applications** and open it there.

<details>
<summary><strong>Verify the workflow, release tag and SHA-256 checksum</strong></summary>

Sign in with a recent [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Run this in the download folder with `tag` set to the exact version you downloaded.

```sh
(
  set -eu
  tag=v0.6.0
  for file in MaskBar-macOS-universal.zip SHA256SUMS.txt; do
    gh attestation verify "$file" -R touka2014/MaskBar \
      --signer-workflow touka2014/MaskBar/.github/workflows/release.yml \
      --source-ref "refs/tags/$tag" --deny-self-hosted-runners
  done
  shasum -a 256 MaskBar-macOS-universal.zip | cmp - SHA256SUMS.txt
)
```

Stop if any check fails. The final comparison is silent on success.

</details>

<details>
<summary>Optional offline verification with the project’s Ed25519 key</summary>

If the release includes `SHA256SUMS.txt.sig`, put it and [`release_signers`](./Resources/release_signers) from a trusted source copy beside the download. Confirm the public key fingerprint independently (`SHA256:GHqyZ+rfd2oBDh2hpNMmj5ztr46icJmq0iYzrVMnEjI`). This verifies the project signature and ZIP integrity only.

```sh
ssh-keygen -Y verify -f release_signers -I maskbar -n maskbar-release \
  -s SHA256SUMS.txt.sig < SHA256SUMS.txt &&
  shasum -a 256 MaskBar-macOS-universal.zip | cmp - SHA256SUMS.txt
```

</details>

> [!NOTE]
> Public builds are **ad-hoc signed and have no Apple notarization**. GitHub’s attestations verify the origin of the build. If macOS cannot verify the developer, only proceed after verifying the files and trusting their source. Try opening once, then look for **Open Anyway** in **System Settings → Privacy & Security**. Stop if macOS reports damage or malware. [Apple’s guidance](https://support.apple.com/en-us/102445)

### Try it with TextEdit

Use your primary display. MaskBar hides the overlay while its settings window is in front, so check each change in TextEdit.

1. In **Mask & Style**, turn on **Only mask configured apps** and choose **System Color**.
2. In **Permissions**, select **Manual**. Use **Match This Menu Bar's Height** if needed.
3. Open TextEdit, then return to MaskBar. Under **App Rules**, click **Add This App** beside TextEdit, or use **Choose App…**. If a rule already exists, edit it directly.
4. Select **Mask**, enter `Draft` and switch to TextEdit. If the mask misses part of the name or covers **File**, return to **Permissions** in MaskBar. Adjust **Left Offset** and **Width**, then check TextEdit again.
5. Click `Draft` to open TextEdit’s menu. In **App Rules**, clear the alias to leave a blank space or choose **Excluded** to restore the name. Press `⌃⌥⌘M` to pause or resume masking.

To match the setup in the screenshots, choose **Automatic** in **Permissions** and grant Accessibility. In **Mask & Style**, select **Auto Blend** and grant Screen Recording. Click **Relaunch MaskBar** if prompted.

### Permissions and privacy

| Feature | What it reads | Without access |
| --- | --- | --- |
| **Automatic** positioning | Accessibility provides the app menu’s title and bounds, plus adjacent menu labels for the preview. | The mask stays hidden. |
| **Manual** positioning | Your rectangle on the primary display. With Accessibility, MaskBar also checks the actual title bounds. | Set the left edge and width yourself. The menu bar limits the height. |
| **Auto Blend** | Screen Recording permits a cropped sample of the title area. | MaskBar uses **System Color**. |
| **Global shortcuts** | macOS registers the two key combinations. | No Input Monitoring permission is needed. |

Only an explicit **Inspect the Whole Menu Bar** request captures the visible menu strip for comparison. Images stay in memory. MaskBar saves your settings and app rules locally.

---

## Defaults and App Rules

| Setting | Initial value | What to expect |
| --- | --- | --- |
| Mask Active | On | The overlay hides while MaskBar itself is in front. |
| Default Mask Text | `Finder` in English | Used for apps without a rule. New rules start with a copy of this text. |
| Only mask configured apps | Off | Turn it on to leave all unlisted apps unchanged. |
| Position / background | Automatic / Auto Blend | Each uses a separate permission. |
| Text Size | 13 pt | Adjustable from 10 to 18 pt. Long aliases are truncated to fit. |
| Manual rectangle | Left 52, top 0, width 100, height 24 pt | Adjust for the display and the app name. |
| Global shortcuts | `⌃⌥⌘M` / `⌃⌥⌘,` | Toggle masking / open Settings. Customize both in **General**. |
| App icons | Menu bar shown, Dock hidden | Reopen MaskBar from Spotlight or Applications if both icons are hidden. |

An [explicit rule](./Sources/MaskBarCore/Settings.swift) takes precedence over the default. A blank rule still covers the name. **Excluded** leaves it visible. Changing the default does not rewrite existing rules.

<p align="center">
  <img src="./docs/images/en-app-rules.png" width="800" alt="App Rules example. Studio Editor and TextEdit show Draft, Notes has a blank mask, and Preview keeps its name.">
</p>

In **General**, you can also enable **Launch Silently at Login**. Window appearance follows its own setting. **System Color**, **Light**, **Dark** and **Custom** mask colors work without screen capture.

---

## Scope and Limitations

> [!WARNING]
> **Check what your audience actually sees.** Auto Blend waits for a matching first frame, so the original name may appear briefly during app switches. Some sharing tools omit floating windows. Test the receiving view before a presentation or recording.

- **Visible area.** Only the app name in the menu bar is covered. Opening the app menu, using `⌘Tab` or showing the Dock can reveal the original name. Window titles and process names stay unchanged.
- **Placement.** Without Accessibility, manual width cannot follow a shorter or longer title. Check both edges. Full screen, auto-hide and display changes can temporarily hide the overlay.
- **Background.** Wallpaper changes and highlights can leave a seam until the next sample. With Auto Blend, expand **Sampling and Menu-Bar Inspection**, click **Inspect the Whole Menu Bar** and switch to the target app. Compare the original and actual images and the RGB differences along the four edges.

---

## How It Works

In **Live Preview**, use **Hold to Peek** to compare the alias with the original. If MaskBar can’t read the adjacent menus, the preview uses sample labels.

### From app switch to visible mask

```mermaid
flowchart TD
    A["Switch apps"] --> B["Check the app rule, menu visibility<br/>and title bounds"]
    B -- "Excluded or unavailable" --> H["Hide the overlay"]
    B -- "Solid style or no capture access" --> E["Use a solid background"]
    B -- "Auto Blend with access" --> F["Sample the title area<br/>and rebuild the background"]
    F --> G["Recheck the target and rule"]
    G -- "Stale or excluded" --> I["Discard the sample"]
    G -- "Current" --> J["Show the alias or a blank mask"]
    E --> J

    style J stroke:#2da44e,stroke-width:2px
    style H stroke:#bf8700,stroke-width:2px
    style I stroke:#cf222e,stroke-width:2px
```

### Why the first frame matters

Switch from **TextEdit → Finder → TextEdit** in quick succession. A capture from the first visit can arrive after the second visit has begun. The process and title rectangle may look identical.

MaskBar gives each target a [generation number](./Sources/MaskBarCore/OverlayTargetState.swift). A change of app, display, rectangle or scale invalidates earlier work. Before displaying a sample, MaskBar checks the generation, foreground app, permissions and current rule again. An exclusion takes effect even if the capture started before you edited the rule.

With **Auto Blend**, ScreenCaptureKit samples the title area while excluding MaskBar’s own windows. MaskBar [reconstructs the background](./Sources/MaskBarCore/BackgroundReconstruction.swift) under the letters. On a stable background the [sampling interval](./Sources/MaskBarCore/SamplingRecovery.swift) increases from **1.5 to 5 to 12 seconds**. A changed sample resets it to 1.5 seconds.

---

## Development

Use Xcode or Command Line Tools with **Swift 6** and Python 3. The overlay smoke test needs a graphical macOS session.

```sh
git clone https://github.com/touka2014/MaskBar.git
cd MaskBar
unset MASKBAR_ARCH CODESIGN_IDENTITY
swift build --build-system native -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
zsh scripts/test.sh
zsh scripts/build-app.sh
open dist/MaskBar.app
```

By default, `dist/` contains an ad-hoc app, a ZIP for the host architecture and a checksum manifest. Use `MASKBAR_ARCH=universal zsh scripts/build-app.sh` for `dist/universal/`. Explicit `arm64` and `x86_64` builds also get separate directories. If you pass a custom directory, use one per architecture.

### Verification suite

[CI](./.github/workflows/ci.yml) checks pushes and pull requests to `main`. Run the following from a clean checkout. For a local preview of unstaged changes, use `python3 -B scripts/privacy.py audit --worktree`.

```sh
python3 -B scripts/privacy.py audit
python3 -B scripts/check-privacy.py
python3 -B scripts/check-release.py
zsh scripts/check-publication.sh
```

[Property tests](./Tests/MaskBarCoreTests/RegressionProperties.swift) exercise app switches, manual bounds and preview updates. To compare local changes to background reconstruction against the checked-out commit, run `zsh scripts/check-reconstruction.sh HEAD`.

The [Z3 model](./scripts/prove.py) checks 57 properties and 15 expected counterexamples. Z3 is a verification tool only. In a dedicated Python virtual environment, run the following.

```sh
python3 -m pip install --require-hashes --only-binary=:all: --no-deps -r scripts/proof-requirements.txt
python3 -B scripts/prove.py
```

A manual [Release](./.github/workflows/release.yml) run checks the same Universal ZIP on Apple silicon and Intel. It keeps the ZIP and checksum manifest for 14 days. Only a push of a matching protected tag pointing to a commit on `main` can trigger provenance attestations and a draft for manual review. The workflow uses no personal signing certificate or project private key.

### Project layout

```text
MaskBar/
├── Sources/MaskBar/        AppKit and SwiftUI, menu position, capture and overlay
├── Sources/MaskBarCore/    Rules, geometry, background reconstruction and localization
├── Tests/MaskBarCoreTests/ Unit tests and generated regression cases
├── Resources/              App icon, Info.plist and project verification key
├── docs/images/            Reviewed screenshots for both READMEs
├── scripts/                Packaging, privacy checks and formal verification
└── .github/workflows/      CI and draft releases
```

### Contributing

For a bug report, include the macOS version, chip, display scale, positioning mode and background style. Describe the shortest reproduction with an example app and a made-up alias. Before sharing screenshots, remove personal names, paths and unrelated menu items, then strip image metadata. For pull requests, list the checks you ran.

---

## License

MaskBar is released under the [**MIT License**](./LICENSE).
