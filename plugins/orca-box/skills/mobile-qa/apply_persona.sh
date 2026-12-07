#!/usr/bin/env bash
# Applies one persona's phone settings to a running emulator, as upstream run_agent.sh
# does, and puts back the fresh-emulator value of every field the persona leaves out.
# Prints one applied: or skipped: line per field for the report's device line.
# Usage: bash apply_persona.sh <persona id> <serial>
set -uo pipefail

persona="${1:?usage: apply_persona.sh <persona id> <serial>}"
serial="${2:?usage: apply_persona.sh <persona id> <serial>}"
case "$serial" in emulator-5554|emulator-5556) ;; *) echo "refusing serial $serial: only emulator-5554 (qa1) or emulator-5556 (qa2)" >&2; exit 1 ;; esac

ADB="$(command -v adb || echo "$HOME/Android/Sdk/platform-tools/adb")"
a() { "$ADB" -s "$serial" "$@"; }
sh_() { a shell "$@" | tr -d '\r'; }

p="$(jq -e --arg id "$persona" '.[] | select(.id == $id and .platform == "android")' "$(dirname "$0")/personas.json")" \
  || { echo "no Android persona $persona in personas.json" >&2; exit 1; }
f() { jq -r "$1 // empty" <<<"$p"; }

# sys.boot_completed stays 1 across a zygote restart, so readiness is the launcher holding focus.
# A "System UI isn't responding" dialog seen after restarts is closed, not waited on.
wait_launcher() {
  local focus
  a wait-for-device
  for _ in $(seq 1 60); do
    focus="$(a shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus)"
    case "$focus" in
      *Launcher*) return 0 ;;
      *"Not Responding"*) a shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null ;;
    esac
    sleep 3
  done
  return 1
}

locale="$(f .locale)"; locale="${locale:-en-US}"
current() { local l; l="$(sh_ getprop persist.sys.locale)"; echo "${l:-en-US}"; }   # a fresh emulator has none: en-US
if [ "$(current)" != "$locale" ]; then
  a root >/dev/null 2>&1; sleep 3; a wait-for-device
  a shell "setprop persist.sys.locale $locale; setprop ctl.restart zygote"; sleep 10
  wait_launcher || echo "warning: the launcher did not come back within 3 minutes of the locale change"
fi
got="$(current)"
if [ "$got" = "$locale" ]; then echo "applied: locale $locale"; else echo "skipped: locale $locale (device reports '$got')"; fi

font="$(f .device.font_scale)"; font="${font:-1.0}"
if a shell settings put system font_scale "$font"; then echo "applied: font scale $font"; else echo "skipped: font scale $font (adb failed)"; fi

theme="$(f .device.theme)"; theme="${theme:-light}"
if [ "$theme" = dark ]; then night=yes; else night=no; fi
if a shell cmd uimode night "$night" >/dev/null; then echo "applied: theme $theme"; else echo "skipped: theme $theme (adb failed)"; fi

if [ "$(f .device.increase_contrast)" = true ]; then contrast=1; else contrast=0; fi
onoff=off; [ "$contrast" = 1 ] && onoff=on
if a shell settings put secure high_text_contrast_enabled "$contrast"; then echo "applied: high contrast text $onoff"; else echo "skipped: high contrast text $onoff (adb failed)"; fi

network="$(f .device.network)"
case "$network" in
  slow)  speed=edge; delay=edge ;;
  flaky) speed=edge; delay=500:3000 ;;   # latency only: the console has no packet loss
  *)     speed=full; delay=none ;;
esac
if a emu network speed "$speed" >/dev/null 2>&1 && a emu network delay "$delay" >/dev/null 2>&1; then
  echo "applied: network ${network:-normal} (speed $speed, delay $delay)"
else
  a emu network speed full >/dev/null 2>&1; a emu network delay none >/dev/null 2>&1
  echo "skipped: network ${network:-normal} (the emulator console refused it)"
fi

geo="$(jq -r '.geo // empty | "\(.[1]) \(.[0])"' <<<"$p")"   # personas.json is lat, lon; geo fix takes lon first
if [ -n "$geo" ]; then
  # shellcheck disable=SC2086
  if a emu geo fix $geo >/dev/null 2>&1; then echo "applied: location $(f '.geo | join(",")')"; else echo "skipped: location (the emulator console refused it)"; fi
fi

filter="$(f .device.color_filter)"
[ -n "$filter" ] && echo "applied: color filter $filter on screenshots only: run screen.py with COLOR_FILTER=$filter"

avd="$(a emu avd name 2>/dev/null | tr -d '\r' | head -1)"
echo "skipped: device $(f .device.name) (profile $(f .device.profile), API $(f .device.android_api)); ran on AVD ${avd:-unknown}, $(sh_ getprop ro.product.model), API $(sh_ getprop ro.build.version.sdk), $(sh_ wm size | tail -1 | sed 's/.*: //'), $(sh_ wm density | tail -1 | sed 's/.*: //') dpi"
