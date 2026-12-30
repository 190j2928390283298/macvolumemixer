# Volume Mixer

A per-application volume mixer and effects rack for Apple Silicon Macs on macOS 14.3 or later,
dressed as a piece of multimedia software from 2002. Swift and SwiftUI on Apple's public Core Audio
process taps. No audio driver, no kernel extension, no restart.

- Volume, mute, EQ, reverb, delay and distortion, separately for every app
- Three skins: Cloudscape, Radioactive Alien, Acid Cyber, plus your own background picture
- A window that bounces like a DVD logo, throws pixel fireworks, and glides when you push it
- Click sparks, a reactive alien mascot and spectrum displays fed by the real audio

> **Status: source complete, not yet compiled or run on a Mac.** See [docs/TESTING.md](docs/TESTING.md)
> before giving it to anyone.

## Documents

| | |
|---|---|
| [Architecture and limitations](docs/ARCHITECTURE.md) | How per-app volume works and what it can't do |
| [Building from Windows](docs/BUILD-FROM-WINDOWS.md) | GitHub, Codemagic, certificates, notarisation |
| [Install and uninstall](docs/INSTALL.md) | Instructions to send to the person using it |
| [Testing](docs/TESTING.md) | What has been checked, and the checklist for a real Mac |

## Quick start

1. Push this folder to a GitHub repository.
2. In Codemagic, add the repository and run **1 - Test build**.
3. Download `VolumeMixer-2.0.0-unsigned.pkg` from the build's artifacts.
4. Follow [docs/INSTALL.md](docs/INSTALL.md), then run **Options › Audio › Run Audio Test**.

## Layout

```
App/Sources/Look/         Skin loader, settings, backgrounds, pixel font
App/Sources/Controls/     Skinned buttons, faders, knobs, menus, visualisers
App/Sources/Motion/       Window movement, drag handle, particle overlay
App/Sources/Views/        Mixer, effects rack, mascot, menu bar, options
App/Resources/Skins/      The three skin files
App/Resources/Art/        Original sky background (regenerate with scripts/art)
Packages/MixerKit/
  Sources/RealtimeAudio/  C and Objective-C: tap, aggregate device, real-time callback, effects
  Sources/MotionCore/     C: window physics and particles
  Sources/MixerCore/      Pure Swift rules: grouping, persistence, session planning
  Sources/MixerEngine/    Core Audio control: processes, devices, sessions
  Tests/                  Unit tests for MixerCore
tests/dsp, tests/motion/  C tests for the callback, effects, physics and particles (any OS)
installer/                Installer definition, pre-install script, uninstaller
scripts/build.sh          Test, build, sign, package, notarise
project.yml               Xcode project definition (XcodeGen)
codemagic.yaml            Codemagic workflows
.github/workflows/        GitHub Actions alternative
```

## Maintaining it

- **Xcode project:** `VolumeMixer.xcodeproj` is generated from `project.yml` by XcodeGen on every
  build, so new source files are picked up automatically. Each build also uploads the generated
  project as `VolumeMixer-xcodeproj.zip` (unzip it into the repository root to open it in Xcode).
- **Version and identifier:** edit `VERSION` and `BUNDLE_ID` in `codemagic.yaml` (and the workflow
  file if you use GitHub Actions). Pick your own `BUNDLE_ID` before the first release and keep it:
  saved volumes and the recording permission are tied to it.
- **Compatibility:** the deployment target is 14.3 in `project.yml`, `Package.swift`, `Info.plist`
  and `installer/distribution.xml`. The compiler rejects newer APIs that lack an availability check.
- **Skins:** colours and control styles are in `App/Resources/Skins/*.json`. A fourth skin needs a
  JSON file and its name in `Skin.allIDs`.
- **Real-time code:** `render.c` and `effects.c` must never allocate, lock or call into Swift or Objective-C.
  Run `bash scripts/test-dsp.sh` after changing it.
- **Logs:** Console.app, filter on subsystem `com.volumemixer`.
- **Adding features:** per-app output routing belongs in `session.m` (choose the sub-device) plus a
  field in `AppVolumeSetting`; a new effect belongs in `effects.c`, with its settings in
  `MixerCore/Effects.swift` and its panel in `Views/EffectsRack.swift`.
