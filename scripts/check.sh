#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
[ -f Makefile ] || fail 'root Makefile missing'
[ -f Tweak/Gun.plist ] || fail 'Tweak plist missing'
[ -f CC/Info.plist ] || fail 'CC Info.plist missing'
grep -Fq '<string>com.apple.springboard</string>' Tweak/Gun.plist || fail 'filter not SpringBoard'
if grep -RInE 'NSURLSession|NSURLConnection' Tweak CC; then fail 'network API found'; fi
grep -Fq 'com.opa334.' Tweak/Tweak.m || fail 'protected prefix missing'
echo 'PASS: checks'
