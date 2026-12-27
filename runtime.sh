#!/bin/sh
set -eu
rev=7b923e60af99239b876f33c192b736623ab573cf
base="$PWD/.runtime"
mkdir -p "$base"
if [ ! -f "$base/CMakeLists.txt" ]; then
  curl -fsSL --retry 2 "https://codeload.github.com/ggml-org/llama.cpp/tar.gz/$rev" -o "$base/src.tar.gz"
  tar xzf "$base/src.tar.gz" -C "$base" --strip-components=1
fi
# AtomicChat labels the Muse projector with its version. Preserve the original GGUF.
loader="$base/tools/mtmd/mtmd-model.cpp"
if ! grep -q '"muse-glimmer-1.5"' "$loader"; then
  sed -i '' '/model.proj_type = projector_type_from_string(proj_type);/i\
            if (proj_type == "muse-glimmer-1.5") proj_type = "muse-glimmer";
' "$loader"
fi
cmake -S "$base" -B "$base/build" -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 "-DCMAKE_C_FLAGS=-ffile-prefix-map=$base=llama.cpp" "-DCMAKE_CXX_FLAGS=-ffile-prefix-map=$base=llama.cpp" "-DCMAKE_OBJC_FLAGS=-ffile-prefix-map=$base=llama.cpp" -DCMAKE_BUILD_TYPE=Release -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DGGML_METAL_EMBED_LIBRARY=ON -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_MTMD=ON -DLLAMA_BUILD_TOOLS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=OFF -DBUILD_SHARED_LIBS=ON
cmake --build "$base/build" --target llama mtmd -j 5
