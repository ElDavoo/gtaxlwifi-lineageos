#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# usage: missing.sh TOP TARGETS...   - after the analysis: lists everything TARGETS need that neither exists nor can be made. The build itself stops
# at the first one, and sync.sh leaves out projects. Exit 1 if something is missing, 0 if not or if it cannot be checked
set -uo pipefail
cd "$1" || exit 1; shift; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; export LC_ALL=C
N=${NINJA:-prebuilts/build-tools/linux-x86/bin/ninja}; F=$(find out -maxdepth 1 -name 'combined-*.ninja' -print | head -1)
if [ ! -x "$(command -v "$N")" ] || [ -z "$F" ]; then echo "cannot be checked: no ninja or no combined-*.ninja"; exit 0; fi
{ "$N" -f "$F" -t inputs "$@" > "$T/in" && "$N" -f "$F" -t targets all > "$T/all"; } 2> "$T/err" || { echo "cannot be checked:"; tail -3 "$T/err"; exit 0; }
[ -s "$T/in" ] && [ -s "$T/all" ] || { echo "cannot be checked: empty lists"; exit 0; }
sort -u "$T/in" > "$T/need"
sed 's/: [^ ]*$//' "$T/all" | sort -u > "$T/made"
comm -23 "$T/need" "$T/made" | while IFS= read -r f; do [ -e "$f" ] || echo "$f"; done > "$T/gone"
# Android's ninja (1.9) lists only the sources as inputs. A module that lacks a dependency has a command that only prints an error (ALLOW_MISSING_DEPENDENCIES)
"$N" -f "$F" -t commands "$@" 2>> "$T/err" | grep -aoE "module [^ ]+ missing dependencies: [^'\"]*" | sort -u > "$T/broken"
echo "$(wc -l < "$T/need") source files needed, $(wc -l < "$T/gone") missing, $(wc -l < "$T/broken") of modules that lack something"
[ ! -s "$T/gone" ] || { echo "== missing"; head -100 "$T/gone"; }
[ ! -s "$T/broken" ] || { echo "== modules"; head -100 "$T/broken"; }
[ ! -s "$T/gone" ] && [ ! -s "$T/broken" ]
