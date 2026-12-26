#!/bin/sh
set -eu
sh ember/native/test.sh verify "$(dirname "$1")" "$1"
