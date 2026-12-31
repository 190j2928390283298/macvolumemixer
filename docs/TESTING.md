# Testing status

The project was written on Linux, with no Mac, no macOS SDK and no Swift compiler.

## Checked

| Check | Result |
|---|---|
| Real-time callback tests (`scripts/test-dsp.sh`, gcc, against stand-in Core Audio types) | Pass, also with AddressSanitizer and UBSan |
| Effects tests: isolation between chains, untouched passthrough, EQ against its curve, echo timing, reverb decay, fuzzed settings | Pass, also with AddressSanitizer, UBSan and ThreadSanitizer |
| Window physics and particle tests: screen edges, fling and glide, screen changes, particle limit | Pass, also with AddressSanitizer and UBSan |
| Interface tests: every screen renders, clicks and drags produce the expected actions, keyboard use, 40,000 random inputs | Pass, also with AddressSanitizer and UBSan |
| The same interface code compiled for a browser, driven with a mouse in headless Chromium | Draws, and volume and EQ dragging work |
| Swift and Objective-C syntax parse (tree-sitter; grammar only, no types) | No errors |
| Plist, YAML, XML files parse | Pass |
| shellcheck on scripts | Two minor style warnings |

## Not checked

- **Compiling** any Swift or Objective-C, including the code that puts the interface on screen.
- The `MixerCore` unit tests: written, never run. CI runs them.
- `scripts/build.sh`, Codemagic, GitHub Actions, signing, notarisation, the installer.
- Every behaviour of the running app.

## On a real Mac (ideally macOS 14.3)

Do the first two before anything else.

| # | Test | Expected |
|---|---|---|
| 1 | Launch | Window and menu bar icon appear, no crash |
| 2 | OPT › Audio › Audio test (twice if prompted) | Tone gets quieter halfway |
| 3 | Play music and a browser video | Both listed with names and icons |
| 4 | Set music to 30 % | Only music gets quieter, with no echo or doubled sound |
| 5 | Mute the browser | Music carries on |
| 6 | Pause for 2 minutes, resume | Level still applied; Mac can sleep while paused |
| 7 | Quit mixer while adjusting | Apps return to normal volume |
| 8 | Reopen the mixer | Saved volumes and mutes apply |
| 9 | Switch output: speakers, Bluetooth, USB or HDMI | Audio follows; headset stays in high quality |
| 10 | Quit and reopen a playing app; open more browser tabs | No stuck silence |
| 11 | Sleep and wake | Still works |
| 12 | Deny the permission | Warning appears; no app is silenced |
| 13 | Menu bar sliders, Options, Quit; ⌘, | All work |
| 14 | Launch at login and Start minimised, then log out and in | Only the menu bar icon appears |
| 15 | Each player size; a small screen | Sharp pixels, nothing cut off |
| 16 | Install, upgrade, uninstall | All succeed |
| 17 | Activity Monitor, idle and while adjusting | Low CPU |

### Effects, looks and movement

| # | Test | Expected |
|---|---|---|
| 18 | Reverb on a music app while a video plays | Only the music echoes |
| 19 | Each effect alone, then reordered; BYPASS | Audible changes; bypass sounds exactly like the original |
| 20 | Save a preset, quit, reopen | Effects and preset return for that app only |
| 21 | Drag knobs and EQ sliders during playback | No clicks, dropouts or stuck controls |
| 22 | Open the mixer | It bounces, with a squash and fireworks at each edge |
| 23 | Move the pointer onto it | It waits; controls are easy to use |
| 24 | Drag the head or a speaker and let go while moving | Bouncing stops; the window glides and slows |
| 25 | Dock at bottom, left and right; second display | Never hidden behind the Dock or menu bar |
| 26 | Own HEIC and PNG background; restart; restore the sky | The picture is kept, then removed |
| 27 | Turn on Reduce Motion | No movement or particles; everything still works |
| 28 | Right-click an app; every dropdown; tooltips; background "None" | Menus appear inside the window; clicks pass through empty areas |
| 29 | Activity Monitor: bouncing with three apps with effects | Smooth, with moderate CPU use |
| 30 | Keyboard only, then VoiceOver | Faders and knobs adjust with arrows and are announced |
