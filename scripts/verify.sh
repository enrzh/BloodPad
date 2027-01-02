#!/bin/bash
# BloodPad's checks for a commit: exit 0 only when every one of them passed.
#   1. native AppKit tests   2. blood check   3. all Blood unit tests   4. offline build of the app binary
# usage: scripts/verify.sh
#   BLOOD            the compiler (default: blood from PATH, else the project toolchain on Predator)
#   BLOOD_PKG_CACHE  the packages pinned in package.lock (default ~/.cache/blood/v1/pkgs)
#   VERIFY_TMP       an existing folder for temporary files (default /Volumes/Predator/Caches/tmp)
# Starts neither BloodPad nor any installed app and uses no network. Everything it builds goes into a fresh folder
# that is moved to the Trash at the end, and a failure to do so fails the run; the tests themselves only write search.txt to the ignored .blood/build.
set -uo pipefail

die() { echo "verify: FAIL $*" >&2; exit 2; }
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
repo=$PWD
version=0.0.27

blood=${BLOOD:-$(command -v blood || echo "/Volumes/Predator/Developer/BloodPad/$version/blood")}
found=$("$blood" --version 2>/dev/null) || die "no working Blood compiler at $blood"
[[ $found == "blood $version "* ]] || die "needs Blood $version, $blood is: $found"
export BLOOD_PKG_CACHE=${BLOOD_PKG_CACHE:-$HOME/.cache/blood/v1/pkgs}
[[ -d $BLOOD_PKG_CACHE ]] || die "no package cache at $BLOOD_PKG_CACHE"
trash=/usr/bin/trash
[[ -x $trash ]] || die "no $trash to clean up with"
base=${VERIFY_TMP:-/Volumes/Predator/Caches/tmp}
[[ -d $base ]] || die "no folder $base for temporary files"
tmp=$(mktemp -d "$base/bloodpad-verify.XXXXXX") || die "can't create a folder in $base"
home=$HOME
cleanup() { # keeps the exit code of the checks, but never ends with 0 while the folder is still there
  local code=$?
  trap - EXIT
  if ! HOME=$home "$trash" -s "$tmp" || [[ -e $tmp ]]; then
    echo "verify: FAIL can't move $tmp to the Trash" >&2
    ((code)) || code=2
  fi
  exit "$code"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

# An own home and no cached verdicts: every test really runs.
mkdir -p "$tmp/home" "$tmp/tmp" "$tmp/.blood/build" && ln -s "$repo/Assets" "$repo/docs" "$repo/bundle.sh" "$tmp/" || die "can't prepare $tmp"
export HOME=$tmp/home TMPDIR=$tmp/tmp BLOOD_NO_VERDICT_CACHE=1

failed=0
step() { # step <name> <command...>; output goes to $log, and its end is shown on failure
  local name=$1 code; shift
  log="$tmp/step.log"
  "$@" >"$log" 2>&1; code=$?
  if ((code == 0)); then echo "verify: PASS $name (exit 0)"; return 0; fi
  failed=1
  echo "verify: FAIL $name (exit $code)"; tail -40 "$log"
  return 1
}

native_tests() { # they look for Assets, docs, bundle.sh and .blood/build in the working directory
  (cd "$tmp" && ./native-tests) || return
  grep -qx 'BloodPad native tests passed' "$log" || { echo "the tests ended without their closing line"; return 1; }
}

unit_tests() { # exit 0 alone isn't enough: each declared test must have run and passed
  local declared sum
  "$blood" test --offline || return
  declared=$(cat src/*.blood | grep -c '^test "')
  sum=$(grep '^ok listed=' "$log") || { echo "no summary from blood test"; return 1; }
  ((declared > 0)) && [[ $sum == *" executed=$declared passed=$declared failed=0 skipped=0 refused=0" ]] \
    || { echo "expected all $declared declared tests to pass"; return 1; }
}

app_build() {
  "$blood" build --offline --opt s --lto full -o "$tmp/BloodPad" || return # as in bundle.sh
  [[ -x $tmp/BloodPad ]] || { echo "no executable was built"; return 1; }
}

echo "verify: $(git rev-parse --short HEAD)$([[ -z $(git status --porcelain) ]] || echo ' with uncommitted changes'), $found"
step "native tests build" xcrun clang -fobjc-arc -framework AppKit -framework Foundation -framework QuartzCore \
  native/BloodPad.m native/tests.m -o "$tmp/native-tests" && step "native tests" native_tests
step "blood check" "$blood" check --offline
step "blood test" unit_tests && echo "verify: $(grep '^ok listed=' "$log")"
step "blood build --offline" app_build

((failed)) && { echo "verify: FAIL after $SECONDS s"; exit 1; }
echo "verify: PASS after $SECONDS s"
