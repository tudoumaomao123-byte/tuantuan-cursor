#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -O -whole-module-optimization Native/{Coat,Ear,Rig,Trunk,Renderer,Motion,Perch,ComposerLocator}.swift Tools/Check.swift -o "$tmp/check"
"$tmp/check"
for name in FollowCheck StrideCheck Gaits UnevenCheck ChaseCheck PerchCheck WindowCheck; do
  xcrun swiftc -O -whole-module-optimization Native/{Coat,Ear,Rig,Trunk,Renderer,Motion,Perch,ComposerLocator}.swift Tools/Stage.swift "Tools/$name.swift" -o "$tmp/$name"
  "$tmp/$name"
done
