<p align="center">
  <img src="docs/ember-icon.png" width="128" height="128" alt="Ember app icon">
</p>
<h1 align="center">Ember</h1>
<p align="center">Chat with local GGUF models on Apple Silicon. Your conversations stay on your Mac.</p>
<p align="center">
  <a href="https://github.com/Harshit28j/Ember/releases"><strong>Download beta 1 · Text chat</strong></a> ·
  <a href="#images-with-muse">Image chat</a> ·
  <a href="docs/compatibility.csv">Model tests</a> ·
  <a href="ember/README.md">Build and test</a>
</p>

![Muse-Glimmer 30B describing Ember’s GitHub page on a Mac, with three local models in the sidebar and image input counts below the chat](docs/ember-vision.png)

*Muse-Glimmer reading a screenshot of Ember’s own README. [Build from source](ember/README.md) to try image chat. Beta 1 supports text chat only.*

Built in [Blood](https://github.com/anomalyco/blood) with an Objective-C++ bridge to [llama.cpp](https://github.com/ggml-org/llama.cpp).

## Start a chat

1. Use an Apple Silicon Mac. The binaries target macOS 15 and newer. Testing so far was on one Mac running 27.2.1.
2. Download the DMG and drag Ember into Applications, or unpack the ZIP. Use one copy at a time.
3. Choose **Open GGUF or folder** and select a trusted text Chat or Instruct GGUF. Choose the folder to see all its GGUF files in the sidebar. No model is bundled. You can also try a Finder drop or Open With. Finder associations depend on your Mac.
4. Send a message. **Info** shows model details, process memory and Metal allocation. Metal allocation is not GPU utilization. The memory check is a rough warning, not a guarantee that a model will fit.

**Beta signing** — This release is ad hoc signed, without Apple Developer ID or notarization. Gatekeeper may prevent opening it. Verify the checksums against the release and review the source or build it yourself if unsure. No Homebrew or external server is needed to run the packaged app.

## Model support

| Tested file | Ten turns | Turn 10 reused / prefilled |
|---|---|---|
| SmolLM2 135M Instruct Q4_K_M | Passed | 250 / 14 |
| Qwen2.5 0.5B Instruct Q4_K_M | Passed | 134 / 12 |
| Muse-Glimmer 1.5 30B IQ3_S | Passed | 135 / 13 |

Tests checked generation, token counts and chat restoration on the listed files. They do not certify response quality. Start with a small [Qwen GGUF](https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF) or [SmolLM2 GGUF](https://huggingface.co/bartowski/SmolLM2-135M-Instruct-GGUF). Models have separate licenses. With split files, keep all parts together and open shard 00001.

Ember supports a subset of decoder-only text GGUFs with recognized templates. Custom templates may format incorrectly. No MLX, safetensors, adapter-only files, embedding models, image generation or general vision support. Muse offers Instant, Balanced and Deep routing without an injected system prompt. Qwen2 uses its own sampling preset. Other recognized models use greedy decoding.

## Images with Muse

Place the [AtomicChat F16 projector](https://huggingface.co/AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF/blob/main/mmproj-Muse-Glimmer-1.5-30B-Uncensored-F16.gguf) beside the original Muse-Glimmer-1.5-30B-Uncensored-IQ3_S.gguf. Load the main file. Use the photo button, drop an image file, or paste a screenshot with ⌘V. Attach one picture per message. Sending a picture alone asks “Describe this image.”

Ember scales pictures to at most 1536 pixels on the long edge. It loads the vision encoder for the image turn and releases it after processing. Image positions include the boundary markers. Follow-ups use the same KV cache. Local snapshots can retain image information. Ember does not archive the original picture. If the cache is lost, reattach the image for visual questions.

To run the two-picture regression test from the repository root after building, use `sh ember/native/test.sh vision /path/to/Muse-Glimmer-1.5-30B-Uncensored-IQ3_S.gguf`.

## Conversation controls

- **New chat** archives the current conversation. **Chats** searches previous conversations. Click Delete and confirm to remove an archive and its cache. Edit and Regenerate save the previous branch.
- Return sends. Shift+Return adds a line to the draft. Escape stops generation. Command-N starts a chat, Command-O opens models, Command-F opens history.
- Click the theme name to cycle through Dark, Light and System. Info offers optional 15-minute idle unload and a fixed-prompt benchmark in a new chat.
- Basic formatting covers headings, bullets, quotes and fenced code with line coloring and copying. Full Markdown and language-aware syntax parsing are not implemented.

## Follow-ups and the KV cache

![A local Qwen2.5 conversation with cache reuse and new input tokens in the Performance panel](docs/ember.png)

Look for **Warm** in the Performance panel. **Cached tokens** shows how much of the conversation Ember reused. **New input tokens** counts what the model processed for this turn, including chat markers.

After sending an image, try a follow-up without attaching it again. In a local test with Muse-Glimmer, Muse answered “Red” when asked about the color and “Circle” when asked about the shape. That follow-up reused all 386 prior positions and processed 17 new tokens.

## Cache and privacy

Ember runs inference in process. No account, network service or telemetry is required. Chat transcripts and per-chat KV snapshots are stored **unencrypted** under `~/Library/Application Support/Ember`. Snapshots can be large and are not automatically pruned. New chat archives the old data rather than deleting it. Quit Ember before manually managing its files.

Warm turns tokenize just the new message and role delimiters. Restored means the prior sequence was loaded from disk. When the cache is incompatible, missing or nearly full, Ember rebuilds from recent complete turns. The full transcript stays available even when older messages no longer fit in the model's context. Cache reuse compares previous positions to all positions before generation. Visible latency includes processing and any internal reasoning. It excludes display refresh and model load time.

## Troubleshooting

If a model fails to load, check the download, architecture, chat template and available memory. Try a smaller quantization. If Finder does not open the model, use the in-app picker. Report bugs with macOS version, chip, model filename and reproduction steps. Avoid posting private conversations or cache files.

MIT for Ember. The bundled runtime and UI have [their own notices](docs/Blood-LICENSE). See also [llama.cpp](docs/llama-LICENSE) and the notices inside Contents/Resources.
