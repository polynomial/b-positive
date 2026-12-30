#!/bin/sh
# ./run.sh [APP OPTIONS] builds and starts the app. ./run.sh test, check and build do only that.
set -eu
cd "$(dirname "$0")"
# Another nix shell around this one may point at an SDK that is too old for the window code.
unset SDKROOT DEVELOPER_DIR MACOSX_DEPLOYMENT_TARGET NIX_CFLAGS_COMPILE NIX_LDFLAGS || true
# Outside `nix develop`, go in. The first time, that builds the compiler from source, which takes minutes.
command -v blood >/dev/null || exec nix develop -c "$PWD/run.sh" "$@"
build() { blood build monitor.main --release -o b-positive; }
case "${1:-}" in
  build) build ;;
  test) shift; exec blood test "$@" ;;
  check) blood check && blood lint ;;
  *) build && exec ./b-positive "$@" ;;
esac
