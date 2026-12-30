#!/bin/bash
# Removes Volume Mixer. Turn off "Launch at login" in the app first if you turned it on.
APP="/Applications/VolumeMixer.app"
ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist" 2>/dev/null)"
ID="${ID:-com.example.volumemixer}"

read -r -p "Remove Volume Mixer and its saved volumes? [y/N] " answer
[[ "$answer" == [yY] ]] || exit 0

/usr/bin/pkill -x VolumeMixer 2>/dev/null
sudo rm -rf "$APP"
sudo /usr/sbin/pkgutil --forget "$ID.pkg" >/dev/null 2>&1
defaults delete "$ID" >/dev/null 2>&1
/usr/bin/tccutil reset All "$ID" >/dev/null 2>&1
echo "Volume Mixer has been removed."
