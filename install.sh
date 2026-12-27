#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

# Close any running PokemonCam app and its user-domain CameraExtension so sysextd
# replaces a clean stopped state and launches the new extension immediately.
osascript -e 'tell application "PokemonCam" to quit' >/dev/null 2>&1 || true
pkill -f 'md.natalie.pokemoncam.CameraExtension' >/dev/null 2>&1 || true
sleep 1

umask 022
xcodegen generate
xcodebuild -project PokemonCam.xcodeproj -target PokemonCam -target ditto-preview -configuration Debug SYMROOT="$PWD/build" -allowProvisioningUpdates build

codesign --verify --deep --strict build/Debug/PokemonCam.app

rm -rf /Applications/PokemonCam.app
cp -R build/Debug/PokemonCam.app /Applications/PokemonCam.app
chmod -R a+rX /Applications/PokemonCam.app

echo "Installed /Applications/PokemonCam.app — launching..."
open -a /Applications/PokemonCam.app

for i in $(seq 1 12); do
  sleep 1
  if swift -e 'import AVFoundation; exit(AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .video, position: .unspecified).devices.contains { $0.localizedName == "PokemonCam" } ? 0 : 1)' 2>/dev/null; then
    echo "PokemonCam is ONLINE!"
    exit 0
  fi
done

echo "WARNING: PokemonCam did not appear in AVFoundation within 12s."
exit 1
