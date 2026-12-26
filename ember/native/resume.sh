#!/bin/sh
set -eu
d=$(mktemp -d)
sh ember/native/test.sh resume "$1" "$d/test.plist" save
sh ember/native/test.sh resume "$1" "$d/test.plist" restore
