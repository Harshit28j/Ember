#!/bin/sh
set -eu
root="$PWD/.runtime"
test="$1"; shift
d=$(mktemp -d)
clang++ -std=c++17 -O2 -fobjc-arc -Wno-deprecated-declarations -I"$root/include" -I"$root/ggml/include" "ember/native/$test.mm" -L"$root/build/bin" -Wl,-rpath,"$root/build/bin" -lmtmd -lllama -framework ImageIO -lggml -framework Metal -framework AppKit -o "$d/test"
DYLD_LIBRARY_PATH="${EMBER_TEST_LIBS:-$root/build/bin}" "$d/test" "$@"
