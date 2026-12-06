#!/usr/bin/env bash
# Logic tests that need no Android toolchain:
#  - Ruby runtime + map optimizer (against mkxp-z's real RPG module source)
#  - RGSS archive extractor (v1 + v3), round-trip against a Python encoder
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# mkxp-z's RPG module (RPG::Map, RPG::Tileset, ...) is embedded as a C array.
SRC="$ROOT/native/.work/mkxp-z"
if [ ! -d "$SRC" ]; then
  git clone -q --depth 1 https://github.com/mkxp-z/mkxp-z.git "$TMP/mkxp-z"
  SRC="$TMP/mkxp-z"
fi
python3 - "$SRC/binding/module_rpg1.rb.xxd" "$TMP/rpg1.rb" <<'PY'
import re, sys
nums = re.findall(r'0x([0-9a-fA-F]{2})', open(sys.argv[1]).read())
open(sys.argv[2], 'wb').write(bytes(int(n, 16) for n in nums).rstrip(b'\0'))
PY

echo "== Ruby runtime & optimizer"
RPG1="$TMP/rpg1.rb" WORK="$TMP/rt" ruby "$HERE/ruby/test.rb" | grep -v '^\[yami\]'
for args in "full xp" "full ess" "full oldess" "panoramic ess" "full resizer" "off resizer" "panoramic resizer" "full midload" "panoramic midload" "off midload" "full custom" "off custom" "panoramic custom" "auto xp"; do
  echo "== widescreen $args"
  mkdir -p "$TMP/w"; WORK="$TMP/w" ruby "$HERE/ruby/wide.rb" $args | grep -v '^\[yami\]'
done

for m in full panoramic off auto; do for st in window border fullscreen; do
  echo "== real Essentials v17 scripts: widescreen $m, $st"
  ( LC_ALL=C.UTF-8 ruby "$HERE/ruby/essentials.rb" $m $st | grep -v '^\[yami' )
done; done

for m in auto panoramic full off; do for b in border0 border1; do
  echo "== Essentials v18 as Pokémon Myth uses it: widescreen $m, $b"
  ( LC_ALL=C.UTF-8 ruby "$HERE/ruby/myth_v18.rb" $m $b | grep -v '^\[yami' )
done; done

for v in plain modified; do
  echo "== Essentials v20/v21 map renderer: $v"
  ( LC_ALL=C.UTF-8 ruby "$HERE/ruby/essentials_v21.rb" $v | grep -v '^\[yami' )
done

echo "== player features: instant text, cheats, minimap"
( LC_ALL=C.UTF-8 ruby "$HERE/ruby/features.rb" | grep -v '^\[yami' )

echo "== Essentials WeakRef under Ruby 3"
( LC_ALL=C.UTF-8 ruby "$HERE/ruby/weakref.rb" 2>/dev/null | grep -v '^\[yami' )

echo "== Ruby 1.8 proc return"
( LC_ALL=C.UTF-8 ruby "$HERE/ruby/proc18_return.rb" 2>/dev/null | grep -v '^\[yami' )

echo "== problem report"
( LC_ALL=C.UTF-8 ruby "$HERE/ruby/report.rb" 2>/dev/null | grep -v '^\[yami' )

echo "== 60 FPS waits"
( LC_ALL=C.UTF-8 ruby "$HERE/ruby/pace60.rb" 2>/dev/null | grep -v '^\[yami' )

echo "== 16:9 menus"
( LC_ALL=C.UTF-8 ruby "$HERE/ruby/wide_ui.rb" 2>/dev/null | grep -v '^\[yami' )

echo "== battle intros"
( LC_ALL=C.UTF-8 ruby "$HERE/ruby/battle_intro.rb" 2>/dev/null | grep -v '^\[yami' )

for v in v21 v17 rmxp; do
  echo "== Yami menus: $v"
  ( LC_ALL=C.UTF-8 ruby "$HERE/ruby/menus.rb" $v 2>/dev/null | grep -v '^\[yami' )
done

echo "== loop watch"
( LC_ALL=C.UTF-8 timeout 60 ruby "$HERE/ruby/loop_watch.rb" 2>/dev/null | grep -v '^\[yami' )

echo "== save states"
( LC_ALL=C.UTF-8 ruby "$HERE/ruby/save_states.rb" 2>/dev/null | grep -v '^\[yami' )

echo "== no top-level instance variables (self is nil in the engine)"
ruby "$HERE/ruby/toplevel_ivars.rb"

echo "== Ruby 1.8 compatibility"
( cd "$TMP" && LC_ALL=C.UTF-8 ruby "$HERE/ruby/ruby18.rb" | grep -v '^\[yami' )

echo "== Win32API compatibility"
( cd "$TMP" && LC_ALL=C.UTF-8 ruby "$HERE/ruby/win32.rb" | grep -v '^\[yami' )

echo "== All scripts together (as the engine loads them)"
R18="$ROOT/app/src/main/assets/yami/scripts/yami_ruby18.rb"
mkdir -p "$TMP/combo"
RPG1="$TMP/rpg1.rb" WORK="$TMP/combo" ruby -r "$R18" "$HERE/ruby/test.rb" | grep -v '^\[yami'
( cd "$TMP" && LC_ALL=C.UTF-8 ruby -r "$R18" "$HERE/ruby/win32.rb" | grep -v '^\[yami' )

echo "== RGSS archives"
( cd "$TMP" && python3 "$HERE/archive/mk.py" \
  && javac -d cls "$ROOT/app/src/main/java/com/lordnordyx/yami/optimize/RgssArchive.java" "$HERE/archive/T.java" \
  && LC_ALL=C.UTF-8 java -Dsun.jnu.encoding=UTF-8 -Dfile.encoding=UTF-8 -cp cls T \
  && diff -r ref out-a.rgssad && diff -r ref out-a.rgss3a && echo "archives: ALL PASS" )
