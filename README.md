# Volume Mixer

A per-application volume mixer for Apple Silicon Macs on macOS 14.3 or later.
Swift and SwiftUI, a menu bar item and a main window, built on Apple's public Core Audio
process taps. No audio driver, no kernel extension, no restart.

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
3. Download `VolumeMixer-1.0.0-unsigned.pkg` from the build's artifacts.
4. Follow [docs/INSTALL.md](docs/INSTALL.md), then run **Settings › Audio › Run Audio Test**.

## Layout

```
App/                      SwiftUI views, menu bar, windows, preferences, Info.plist, icon
Packages/MixerKit/
  Sources/RealtimeAudio/  C and Objective-C: tap, aggregate device, real-time callback
  Sources/MixerCore/      Pure Swift rules: grouping, persistence, session planning
  Sources/MixerEngine/    Core Audio control: processes, devices, sessions
  Tests/                  Unit tests for MixerCore
tests/dsp/                Tests for the real-time callback (run on any OS)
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
- **Real-time code:** `render.c` must never allocate, lock or call into Swift or Objective-C.
  Run `bash scripts/test-dsp.sh` after changing it.
- **Logs:** Console.app, filter on subsystem `com.volumemixer`.
- **Adding features:** per-app output routing belongs in `session.m` (choose the sub-device) plus a
  field in `AppVolumeSetting`; EQ or boost belongs in `render.c`.
