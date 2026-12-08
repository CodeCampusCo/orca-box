#!/usr/bin/env bash
# Installs the Android tools for mobile QA into the caller's home, without sudo:
# a JDK, the SDK command-line tools, platform-tools, the emulator, one system image
# and the AVDs qa1 and qa2. Run it before every QA session: when everything is in
# place it exits at once. Usage: bash install-android.sh
set -euo pipefail

JDK_TAG="jdk-17.0.21.1+2"
JDK_FILE="OpenJDK17U-jdk_x64_linux_hotspot_17.0.21.1_2.tar.gz"
JDK_SHA256="0b0ac5eab6db6abaec68c9913bcddb31321e5da411c45073d520d9c125e6f7b4"
# cmdline-tools 22.0: from 23.0 on, sdkmanager is a shim for the "Android CLI" (bin/android),
# which downloads a binary of its own that nothing verifies and sends usage metrics.
CLT_BUILD="15859902"
# SHA-1 in Google's repository manifest: 040d3996a65543d22ec4bf73e4c37aa37a8d4af4.
CLT_SHA256="4e4c464f145a7512b57d088ac6c278c03c9eea610886b35a5e0804e74eedf583"
IMAGE="system-images;android-34;google_apis;x86_64"
AVDS="qa1 qa2"
AVD_DEVICE="pixel_6"
# Start values, to be set from measurements: RAM per emulator in MB, cores per emulator.
AVD_RAM_MB=2048
AVD_CORES=2

VERSION="jdk=$JDK_TAG clt=$CLT_BUILD image=$IMAGE device=$AVD_DEVICE ram=$AVD_RAM_MB cores=$AVD_CORES"
ROOT="$HOME/Android"
SDK="$ROOT/Sdk"
STAMP="$ROOT/.mobile-qa-installed"

# Refuse before any download.
fail=""
[ "$(uname -m)" = x86_64 ] || fail="$fail
- the machine is $(uname -m), not x86_64"
if [ ! -e /dev/kvm ]; then
  fail="$fail
- /dev/kvm is missing (no nested virtualization)"
elif [ ! -r /dev/kvm ] || [ ! -w /dev/kvm ]; then
  fail="$fail
- /dev/kvm is not readable and writable by $(id -un) (not in group kvm?)"
fi
grep -qw memory "/sys/fs/cgroup/user.slice/user-$(id -u).slice/user@$(id -u).service/cgroup.controllers" 2>/dev/null || fail="$fail
- systemd does not delegate the memory controller to $(id -un)'s user manager, so the emulator's MemoryMax would be ignored"
python3 -s -c 'import PIL' 2>/dev/null || fail="$fail
- python3 has no Pillow (package python3-pil): rerun setup-box.sh on the box"
if [ -n "$fail" ]; then
  echo "mobile QA cannot run here:$fail
Mobile QA needs an x86_64 box with nested KVM; the Apple Silicon fallback VM has none." >&2
  exit 1
fi

if [ -f "$STAMP" ] && [ "$(cat "$STAMP")" = "$VERSION" ]; then exit 0; fi

# One installer at a time: sdkmanager is not safe to run concurrently.
mkdir -p "$ROOT"
exec 9>"$ROOT/.install.lock"
flock 9
if [ -f "$STAMP" ] && [ "$(cat "$STAMP")" = "$VERSION" ]; then exit 0; fi
# SKILL.md boots emulators under this same lock, so none can start while this runs.
if systemctl --user is-active --quiet mobile-qa-qa1 mobile-qa-qa2; then
  echo "an emulator is running (mobile-qa-qa1 or mobile-qa-qa2): the SDK is not updated under it; run this again when it has stopped" >&2
  exit 1
fi
rm -f "$STAMP"

TMP="$(mktemp -d "$ROOT/.tmp.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

fetch() {   # url file sha256
  curl -fL --retry 3 -o "$2" "$1"
  echo "$3  $2" | sha256sum -c --quiet -
}

# The JDK is used only by the SDK tools and Gradle builds; not put on any PATH.
if [ "$(cat "$ROOT/jdk-17/.pin" 2>/dev/null)" != "$JDK_FILE" ]; then
  echo "Installing $JDK_TAG"
  fetch "https://github.com/adoptium/temurin17-binaries/releases/download/${JDK_TAG/+/%2B}/$JDK_FILE" "$TMP/jdk.tgz" "$JDK_SHA256"
  mkdir "$TMP/jdk"
  tar -xzf "$TMP/jdk.tgz" -C "$TMP/jdk" --strip-components=1
  echo "$JDK_FILE" > "$TMP/jdk/.pin"
  rm -rf "$ROOT/jdk-17"
  mv "$TMP/jdk" "$ROOT/jdk-17"
fi
export JAVA_HOME="$ROOT/jdk-17"
export ANDROID_HOME="$SDK"

CLT="$SDK/cmdline-tools/latest"
if [ "$(cat "$CLT/.pin" 2>/dev/null)" != "$CLT_BUILD" ]; then
  echo "Installing command-line tools $CLT_BUILD"
  fetch "https://dl.google.com/android/repository/commandlinetools-linux-${CLT_BUILD}_latest.zip" "$TMP/clt.zip" "$CLT_SHA256"
  # No unzip on the VM image; zipfile drops file modes, so they are set from the archive.
  # bin/android is left out so that nothing can start the Android CLI.
  python3 -s - "$TMP/clt.zip" "$TMP/clt" <<'EOF'
import os, sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    for i in z.infolist():
        if i.filename == "cmdline-tools/bin/android":
            continue
        path = z.extract(i, sys.argv[2])
        mode = (i.external_attr >> 16) & 0o777
        if mode:
            os.chmod(path, mode)
EOF
  echo "$CLT_BUILD" > "$TMP/clt/cmdline-tools/.pin"
  mkdir -p "$SDK/cmdline-tools"
  rm -rf "$CLT"
  mv "$TMP/clt/cmdline-tools" "$CLT"
fi
sdkmanager() { "$CLT/bin/sdkmanager" --sdk_root="$SDK" "$@"; }

# Accepts the Android SDK license terms on the box owner's behalf.
(yes || true) | sdkmanager --licenses >/dev/null

# sdkmanager checks each package against Google's manifest but always takes the latest revision.
sdkmanager "platform-tools" "emulator" "$IMAGE"
sdkmanager --list_installed > "$ROOT/installed.txt"

set_ini() {   # file key value
  if grep -q "^$2[ ]*=" "$1"; then
    sed -i "s|^$2[ ]*=.*|$2=$3|" "$1"
  else
    echo "$2=$3" >> "$1"
  fi
}
existing="$("$CLT/bin/avdmanager" list avd -c)"
for avd in $AVDS; do
  if ! grep -qx "$avd" <<<"$existing"; then
    echo no | "$CLT/bin/avdmanager" create avd -n "$avd" -k "$IMAGE" -d "$AVD_DEVICE" >/dev/null
  fi
  ini="$HOME/.android/avd/$avd.avd/config.ini"
  set_ini "$ini" hw.ramSize "$AVD_RAM_MB"
  set_ini "$ini" hw.cpu.ncore "$AVD_CORES"
  set_ini "$ini" hw.keyboard no
done

# Exec wrappers: the emulator finds its libraries relative to its own path, so no symlinks.
mkdir -p "$HOME/.local/bin"
wrap() {   # name binary
  local f="$HOME/.local/bin/$1" body
  if [ -e "$f" ] && ! grep -qF "Android/Sdk/$2" "$f"; then
    echo "not replacing $f: it is not this skill's wrapper" >&2
    return
  fi
  body="#!/bin/sh
export ANDROID_HOME=\"\${ANDROID_HOME:-\$HOME/Android/Sdk}\"
exec \"\$HOME/Android/Sdk/$2\" \"\$@\""
  if [ "$(cat "$f" 2>/dev/null)" != "$body" ]; then
    printf '%s\n' "$body" > "$f"
    chmod 755 "$f"
  fi
}
wrap adb platform-tools/adb
wrap emulator emulator/emulator

if ! "$SDK/emulator/emulator" -accel-check; then
  echo "emulator -accel-check failed: not marking the install complete" >&2
  exit 1
fi

echo "$VERSION" > "$STAMP"
du -sh "$ROOT" "$HOME/.android/avd"
