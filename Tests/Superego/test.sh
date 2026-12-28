#!/bin/sh
# Run the installed extension with the app's own type checker and scripted test daemon.
set -eu
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d /tmp/deskbit-superego.XXXXXX)
trap 'rm -rf "$scratch"' EXIT
home=$(cd "$scratch" && pwd -P)
extension="$home/.superego/user-extensions/deskbit"
mkdir -p "$extension" "$home/tmp"
cp Sources/Deskbit/Superego/daemon.ts Tests/Superego/deskbit.test.ts "$extension/"
cd "$extension"
app=/Applications/Superego.app/Contents
env -i HOME="$home" TMPDIR="$home/tmp" PATH="$PATH" ELECTRON_RUN_AS_NODE=1 \
    "$app/MacOS/Superego" "$app/Resources/app.asar/out/main/cli.js" extension test
