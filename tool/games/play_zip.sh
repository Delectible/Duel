#!/usr/bin/env bash
# The zip Play Console imports Duel's achievements from (Play Games
# Services > Achievements > Import): names, words, points and icons, from
# lib/core/games/store_achievements.dart.
#
#   tool/games/play_zip.sh [out.zip]
set -euo pipefail
cd "$(dirname "$0")/../.."
out=$(realpath -m "${1:-build/duel-achievements.zip}")
dir=$(mktemp -d)
ACHIEVEMENTS="$dir" "${FLUTTER:-flutter}" test test/friends/store_achievements_test.dart
mkdir -p "$(dirname "$out")"
python3 - "$dir" "$out" <<'PY'
import os, sys, zipfile
with zipfile.ZipFile(sys.argv[2], 'w', zipfile.ZIP_DEFLATED) as z:
    for f in sorted(os.listdir(sys.argv[1])):
        z.write(os.path.join(sys.argv[1], f), f)
PY
echo "$out"
