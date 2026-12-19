#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
source env.sh
identity="${BETTERMEMORY_SIGNING_IDENTITY_SHA1:-A505B08900C56A28709479297A049525A2A187C6}"
[[ "$identity" =~ '^[[:xdigit:]]{40}$' ]] || { echo "Invalid signing identity fingerprint" >&2; exit 1; }
identity="${(U)identity}"
case "${1:-}" in
  --require-identity) required=true ;;
  "") required=false ;;
  *) echo "Usage: ./build-app.sh [--require-identity]" >&2; exit 1 ;;
esac
if [[ "$(security find-identity -v -p codesigning)" != *"$identity"* ]]; then
  if $required; then
    echo "Release signing identity unavailable" >&2
    exit 1
  fi
  echo "Using an ad hoc signature for this local build." >&2
  identity=-
fi
app="outputs/BetterMemory.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/AppIcon.iconset
swiftc "${flags[@]}" -O -whole-module-optimization Sources/*.swift -o "$app/Contents/MacOS/BetterMemory"
swiftc Icon.swift -o .build/icon
.build/icon
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cp -R Resources/*.lproj Resources/Music "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/"
cp Info.plist "$app/Contents/Info.plist"
codesign --force --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
if [[ "$identity" != "-" ]]; then
  codesign -d --extract-certificates=.build/signer- "$app"
  actual=$(openssl x509 -inform DER -in .build/signer-0 -noout -fingerprint -sha1 | sed 's/^.*=//; s/://g')
  [[ "${(U)actual}" == "$identity" ]] || { echo "Unexpected signing certificate" >&2; exit 1; }
  requirement=$(codesign -d -r- "$app" 2>&1)
  [[ "$requirement" == *"certificate root = H\"${(L)identity}\""* ]] || {
    echo "Signature does not match the self-signed release certificate" >&2
    exit 1
  }
fi
ditto -c -k --norsrc --keepParent "$app" outputs/BetterMemory.zip
echo "$PWD/$app"
