#!/bin/bash
# Opens each screen with made-up people and takes a picture of it, in a simulator
# of its own that is deleted afterwards.
# Usage: Scripts/pictures.sh <path to Localcal.app> <folder> [iPhone|iPad] [name…]
set -euo pipefail
app=$1 out=$2 kind=${3:-iPhone}
shift 3 2>/dev/null || shift $#
wanted=" $* "
mkdir -p "$out"

screens=(
  "day|" "day-free|-show 2026-12-23" "month|-tab month" "event|-show event" "event-series|-show series" "event-device|-show device"
  "new|-show new" "new-empty|-show empty" "edit|-show edit" "edit-repeat|-show repeat" "who|-show who" "invite|-show invite" "invite-nameless|-show invite -nameless YES"
  "import|-show import" "answer|-show answer" "review|-show questions" "settings|-show settings" "sync|-show settings -sync YES" "search|-show search" "setup|-show setup" "welcome|-show welcome"
  "day-dark|" "month-dark|-tab month" "event-dark|-show event" "new-dark|-show new"
)

case $kind in iPad) type=$(xcrun simctl list devicetypes | grep -o 'com.apple.*iPad-Pro-13[^)]*' | tail -1) ;; *) type=$(xcrun simctl list devicetypes | grep -oE 'com.apple.CoreSimulator.SimDeviceType.iPhone-[0-9]+\)' | tr -d ')' | sort -t- -k2 -n | tail -1) ;; esac
runtime=$(xcrun simctl list runtimes | grep -o 'com.apple.CoreSimulator.SimRuntime.iOS[^ ]*' | tail -1)
device=$(xcrun simctl create localcal-pictures "$type" "$runtime")
trap 'xcrun simctl delete "$device"' EXIT
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" > /dev/null
xcrun simctl status_bar "$device" override --time 10:06 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
# Without the page about sliding over the keys.
xcrun simctl spawn "$device" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
xcrun simctl install "$device" "$app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")

for screen in "${screens[@]}"; do
  name=${screen%%|*} arguments=${screen#*|}
  [[ $wanted == "  " || $wanted == *" $name "* ]] || continue
  case $name in *-dark) mode=dark ;; *) mode=light ;; esac
  xcrun simctl ui "$device" appearance $mode
  ready=$(mktemp -u)
  # shellcheck disable=SC2086
  xcrun simctl launch --terminate-running-process "$device" "$bundle" -demo -ready "$ready" -AppleLanguages '(en-US)' -AppleLocale en_US $arguments > /dev/null
  for _ in $(seq 100); do [[ -e $ready ]] && break; sleep 0.2; done
  [[ -e $ready ]] || echo "$name wasn’t ready after 20 seconds" >&2
  rm -f "$ready"
  # The keyboard and the pages come to rest.
  sleep 1
  xcrun simctl io "$device" screenshot "$out/$kind-$name.png" 2> /dev/null
  echo "$name"
done
