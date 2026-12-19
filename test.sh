#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
source env.sh
mkdir -p .build/fixtures
(
  cd .build/fixtures
  function fixture() { ffmpeg -loglevel error -y -f lavfi -i "$@"; }
  fixture 'testsrc2=size=480x800' -frames:v 1 1.jpg
  fixture 'testsrc=size=960x540' -frames:v 1 2.jpg
  fixture 'testsrc2=size=640x480' -frames:v 1 3.jpg
  for i in {4..999}; do ln -f "$((i % 3 + 1)).jpg" "$i.jpg"; done
  fixture 'color=c=red:s=640x360:r=30:d=0.5' -f lavfi -i 'color=c=blue:s=640x360:r=30:d=1.5' -filter_complex 'concat=n=2:v=1:a=0' -c:v libx264 1000.mp4
  fixture 'sine=frequency=440:duration=0.7' a.wav
  fixture 'sine=frequency=660:duration=0.6' b.m4a
  fixture 'sine=frequency=440:duration=4.5' ../first.wav
  fixture 'sine=frequency=660:duration=4' ../second.m4a
  fixture 'color=c=blue:s=640x360:r=30:d=3' -f lavfi -i 'sine=frequency=880:duration=3' -af volume=0.25 -c:v libx264 -c:a aac ../tone.mp4
  fixture 'sine=frequency=440:duration=1.6' -af "volume=0:enable='lt(t,0.28)+gt(t,1.31)'" ../bed.wav
)
python3 Tests/ColorFixtures.py
swiftc "${flags[@]}" Sources/{Project,Media,Audio,Render,Export,Styles}.swift Tests/{Check,ColorCheck}.swift -o .build/check
.build/check
python3 Tests/AudioCheck.py
ui=".build/StudioCheck.app/Contents"
mkdir -p "$ui/MacOS" "$ui/Resources"
cp Info.plist "$ui/Info.plist"
plutil -replace CFBundleIdentifier -string app.bettermemory.studiocheck "$ui/Info.plist"
plutil -replace CFBundleExecutable -string StudioCheck "$ui/Info.plist"
cp -R Resources/*.lproj Resources/Music "$ui/Resources/"
swiftc "${flags[@]}" Sources/{Audio,Editor,Export,Inspector,Media,Project,Render,Studio,Swap,Styles,StylePicker,MusicLibrary}.swift Tests/StudioCheck.swift -o "$ui/MacOS/StudioCheck"
for lang in de en; do
  "$ui/MacOS/StudioCheck" -AppleLanguages "($lang)" -TestLanguage "$lang"
done
