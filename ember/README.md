# Building Ember

From the repository root on Apple Silicon, install Xcode command-line tools, CMake and Python 3. The build fetches the pinned llama.cpp source during the first build. Blood 0.0.23 is installed inside the checkout.

```sh
curl -fsSL https://raw.githubusercontent.com/anomalyco/blood/f3fc22cb0beab5bef698feaf274a7d472deb61af/tools/install/install.sh -o /tmp/ember-install-blood.sh
sh /tmp/ember-install-blood.sh --version 0.0.23 --root "$PWD/.blood"
(cd ember && ../.blood/bin/blood pkg fetch)
sh bundle.sh
(cd ember && ../.blood/bin/blood check && ../.blood/bin/blood lint && ../.blood/bin/blood test --engine vm)
shasum -a 256 -c SHA256SUMS.txt
hdiutil verify Ember-arm64.dmg
```

Use the app bundle to run. Blood's native test provider does not locate the packaged dylibs. The VM runs the two pure Blood tests. For real local inference tests after building, pass an absolute GGUF path to these commands from the root.

```sh
sh ember/native/test.sh compat "$MODEL"
sh ember/native/resume.sh "$MODEL"
sh ember/native/test.sh modes "$MODEL"
```

The first command accepts multiple files. It verifies ten nonempty turns per file, each prefill against the newly framed prompt length, then switches chats and checks restored positions. The second checks word recall across two processes and expects an instruction-following model. The third is for Muse. Results are stochastic. See ../docs/compatibility.csv and ../docs/resume.txt for one local run.

Blood owns the window and controls. native/engine.mm handles inference and sampling, desktop.inc bridges AppKit and local archives, cache.inc checks compatibility and saves the sequence. Rebuild with sh bundle.sh after changes. Tagged pushes matching v* run the prerelease workflow. The first beta was packaged locally.
