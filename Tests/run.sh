#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tempdir=$(mktemp -d)
trap 'rm -rf "$tempdir"' EXIT
swiftc -O Cubie/Core/*.swift Tests/main.swift -o "$tempdir/check"
"$tempdir/check"
