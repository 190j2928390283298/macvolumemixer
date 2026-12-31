# Audio architecture

## The problem

Core Audio has no "set this other app's volume" property. To change one app's level, something has
to get hold of that app's samples, scale them, and play them in place of the originals.

## Options considered

| Approach | Verdict |
|---|---|
| **Core Audio process taps** (macOS 14.2+) | **Chosen.** Public API, no install components, per-process capture with built-in muting of the original. |
| Audio Server Plug-in (virtual device that applies per-client gain) | Public and works on older systems, but needs a driver in `/Library/Audio/Plug-Ins/HAL`, an admin install, a Core Audio restart, and must become the default output, so a fault affects all sound. Kept as a fallback plan only. |
| ScreenCaptureKit | Captures audio but cannot mute the original, so it cannot lower anything. |
| Kernel extension | Deprecated and needs reduced security on Apple Silicon. |
| Private APIs, code injection | Ruled out by the requirements. |

## Signal path

```
App A (and its helper processes)
   │
   ▼
process tap (stereo, mutedWhenTapped) ── the original is silenced while the tap is read
   │
   ▼
private aggregate device = [your output device] + [the tap]
   │
   ▼
real-time callback in C: sample × gain (10 ms ramp), peak meter
   │
   ▼
your output device
```

One such chain exists per adjusted app. **Apps left at 100 % and unmuted are never tapped.**
The system default output is not changed, so the keyboard volume keys keep working.

Nothing else is needed: **no driver or helper to install, and no restart.** The user grants one
permission (audio recording), which macOS requires for any tap.

## Safety rules built in

- **Listen before muting.** Without permission, a tap returns silence and no error. A muting tap
  would then silence the app. So the first tap after launch only listens; muting starts once real
  audio has been received. If nothing arrives for 8 seconds of playback, the app shows a warning
  and changes nothing.
- **Quitting or crashing restores normal audio**, because taps belong to the process that made them.
- **Stale taps** (silence while an app reports it is playing) are rebuilt, with increasing delays.
- **Sleep:** audio IO stops after 60 seconds without playback so the Mac can idle.
- **Headset microphones** are excluded from the callback, so Bluetooth headphones should not drop
  into call-quality mode.

## Components

- `RealtimeAudio` (C, Objective-C): creates and destroys sessions; the callback shares only atomics
  with the rest of the program. Objective-C is used for `CATapDescription` to avoid SDK Swift
  overlay symbols that are missing on macOS 14.
- `MixerCore` (Swift): which processes belong to which app, what is saved, when a session should
  exist and run. No audio APIs, so it is unit tested.
- `MixerEngine` (Swift): runs on one serial queue; watches processes and devices and applies the plan.
- `SkinKit` (C): draws the whole interface into a bitmap, handles hit testing, menus, keyboard focus
  and the list of controls for VoiceOver, and reports what the user did as a queue of actions.
- App (AppKit, with SwiftUI only for the menu bar item): shows that bitmap scaled up without
  smoothing and carries out the actions. It never touches Core Audio directly.

## Interface

The look depends on exact pixels (bitmap fonts, bevels, dithering), which standard controls cannot
produce, so nothing on screen is a system control except the menu bar icon and the file picker.
The consequences: VoiceOver sees the controls through accessibility elements that the app builds by
hand, text is limited to the built-in ASCII font (names are transliterated), and tooltips and menus
are drawn inside the window.

## Effects

Each controlled app has its own tap, aggregate device, IOProc and `MXChain`. Audio goes
tap → that app's chain (in your chosen order) → that app's volume → output. There is no shared bus,
so one app's reverb cannot reach another app.

- The chain's buffers are allocated once, on the control thread, the first time the app uses an
  effect. Parameter changes cross to the audio thread through a lock-free triple buffer.
- With nothing enabled the samples pass through bit for bit.
- Effects add no buffering delay (reverb pre-delay and echo time are deliberate). A soft limiter
  keeps boosted signals below full scale.
- Visualisers read a small ring buffer off the audio thread; the spectrum is computed at 30 Hz on
  the engine queue.
- With "Animate apps I haven't changed" on, those apps get a listen-only tap while the mixer is on
  screen. They are never muted or altered.

## Window movement

`MotionCore` does the physics in screen points; `WindowMotion.swift` feeds it from a display link
that stops when the window is at rest. Fireworks and sparks are drawn in a separate transparent,
click-through window.

## Limitations

- Distortion is not oversampled, so hard settings alias. The reverb is a classic comb and all-pass
  design, not a convolution reverb.
- Echo time is limited to 2 seconds.
- While visualisers or effects are listening, macOS shows its audio recording indicator.
- The window bounces within the screen it is on; drag it to move it to another screen.


- **macOS 14.3 is unproven.** The tap API is declared from 14.2, so it exists on 14.3, but I found
  no confirmed report of it working on 14.2 or 14.3, and popular mixers require 14.4, 15 or later.
  Run the audio test first. If it fails, updating to the latest Sonoma (14.x) is the cheapest fix.
  If that is not possible, the fallback is a virtual-device driver, which is not included.
- **Stereo only.** An adjusted app is mixed down to stereo; surround or spatial output is lost for
  it. At 100 % it is untouched.
- **Brief full-volume moment.** Possible for a fraction of a second when an adjusted or muted app
  starts playing after launch or after a long silence.
- **Recording indicator.** macOS can show its audio/recording indicator while a tap is running,
  although nothing is recorded or stored.
- **No boost** above 100 %.
- **Whole apps only:** two tabs in one browser can't be set separately.
- **Safari** audio comes from a shared WebKit process; it is matched to Safari by the English
  process name. In other languages it appears as "Web Content".
- **Multi-Output or Aggregate Devices** as the output may fail; choose a single device.
- **Added latency** on adjusted apps is about one or two audio buffers. Not measured.
- Screen recorders will hear an adjusted app at its adjusted level, via Volume Mixer.
- Calls (FaceTime, Zoom and similar) and DRM-protected playback have not been tried.
