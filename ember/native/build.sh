#!/bin/sh
set -eu
cd "$(dirname "$0")"
clang++ -std=c++17 -O2 -fobjc-arc -mmacosx-version-min=15.0 -I../../.runtime/include -I../../.runtime/ggml/include -c engine.mm -o engine.o
ar rcs libember.a engine.o
cp -L ../../.runtime/build/bin/*.dylib .
