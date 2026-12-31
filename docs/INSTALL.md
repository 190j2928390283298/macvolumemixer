# Installing Volume Mixer

Needs an Apple Silicon Mac with macOS 14.3 or later.

## Install

1. Double-click the `.pkg` and follow the steps. Enter your Mac password when asked.
2. **If the file name ends in `-unsigned`**, macOS will refuse to open it. Right-click (or
   Control-click) the file, choose **Open**, then **Open** again. If there is no Open button, go to
   System Settings › Privacy & Security, scroll down and click **Open Anyway**. Only do this for a
   file you got directly from the person who built it.
3. Open **Volume Mixer** from Applications. A sliders icon appears in the menu bar.

No restart and no audio driver.

## First use: check that it works

1. Click **OPT** under the alien's eyes, open the **Audio** tab and click **Audio test**.
2. macOS should ask to allow audio recording. Click **Allow**, then run the test again.
3. You should hear a tone that becomes much quieter halfway through.

If you hear nothing:

- Open System Settings › Privacy & Security and look for Volume Mixer under
  **Screen & System Audio Recording**, **Screen Recording** or **Microphone** (the name differs
  between macOS versions). Turn it on, then quit and reopen Volume Mixer.
- Still nothing: go to **OPT › Audio › Copy diagnostics** and send the text to the builder.

## Using it

- Play something, then move that app's slider. At 100 % the app is left completely alone.
- Click the speaker button to mute one app.
- Closing the window leaves the mixer running in the menu bar. **Quit** is in the menu.
- Turn on **Launch at login** under **OPT › General**.
- macOS may show a recording indicator while the mixer is listening to apps. Nothing is recorded.
- Click **FX** on an app for its equaliser, reverb, echo and distortion.
- The window bounces when it opens. Drag the head, a speaker or a title bar to stop it; **DVD**
  starts it again. Backgrounds, player size, movement and sparks are under **OPT**.

## Updating

Run the newer `.pkg`. With unsigned builds macOS asks for the permission again after each update;
if it doesn't work afterwards, remove Volume Mixer from the permission list and reopen it.

## Uninstall

1. Turn off **Launch at login**, then quit Volume Mixer.
2. Unzip `Uninstall-VolumeMixer.zip`, right-click `uninstall.command` and choose **Open**.

Or by hand: drag Volume Mixer from Applications to the Bin.
