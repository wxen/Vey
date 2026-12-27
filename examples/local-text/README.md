# Local text on one Mac

Run a small model in the foreground and select it in Vey. Once the program, weights and Python environment are present, the service needs no account or cloud inference. The signed apps do not bundle the server or model.

Use this **offline option for short, low-stakes tasks**. Check extracted numbers, names and instructions. In the [notebook trial](measurements/README.md) the model frequently included an expected word but failed to follow the requested format. Its performance does not establish parity with a hosted model.

The sample test runners exit with a failure if the host or transport fails. A zero exit status alone cannot establish accuracy. Check the per-case completion and answer fields, including the results of any local tools.

## Build and run

Use an Apple Silicon Mac with macOS 14 or newer, Xcode command line tools, CMake, Ninja and Python 3.13. The reviewed host ran macOS 27.2.1. Native instructions depend on the build host, so build on the target Mac. Reserve at least 2 GiB for a fresh build.

From `examples/local-text` the first three commands prepare an isolated environment and download pinned dependencies. The final one runs the local server.

```sh
python3.13 -m venv .venv
.venv/bin/python -m pip install --only-binary=:all: -r requirements.txt
.venv/bin/python -IB build.py build
.venv/bin/python -IB server.py --server build/llama-server --model build/Qwen3-0.6B-Q8_0.gguf
```

Pass `--cpu` to the last command if Metal is unavailable. For an offline rebuild, supply `--cache /path/to/verified-inputs` to the build command. That directory needs `source.tgz`, `Qwen3-0.6B-Q8_0.gguf` and `Qwen3-LICENSE`. [The builder](build.py) verifies the three SHA-256 digests, requires a new destination and stops on mismatch. Review upstream changes before updating a pin. Binary hashes can vary between builds.

Wait for **READY**. Add a chat service under **Settings → Services** on this Mac.

| Setting | Value |
| --- | --- |
| API format | OpenAI Chat Completions (`openai`) |
| API root | `http://127.0.0.1:19648/v1` |
| Model | `vey-local` |
| API key | Use the private key file path printed at startup. The default is `~/.config/vey-text/access.key` |
| Proxy and backup key | Leave blank |
| Concurrency | One request |
| Input budget | Start at 4,096 in Vey. The engine has an 8,192-token window and caps new output at 2,048 tokens. |

Check the connection, save and choose the model in chat. A loopback address on a phone points to the phone itself. Do not expose this listener or copy a local key to a hosted provider.

**To keep a turn local**, disable remote fallback and external tools. Avoid remote memory extraction, progress descriptions, recognition and speech output. Check the destinations before sending. The local server cannot control other services you enable in the client.

Press Control-C to finish. There is no login service. To rotate a key, stop the helper, remove only its private key file, start again and update the saved credential. Never reuse a provider key or proxy password.

## Limits and privacy

The adapter checks the numeric loopback address, port, exact Host and one bearer token. It rejects browser origins and forwarding headers. Only the model list and text chat are allowed. Another launch on the same port stops before loading the weights. Do not share this computer login with untrusted users.

The engine runs on a private Unix-domain socket with a minimal environment. The adapter does not send it the incoming authorization header. The embedded web interface, built-in agent, tools and persistent prompt cache are disabled. Vey can still process generated function requests under its own policies. Model state may remain in process memory until exit.

Requests must be complete JSON bodies with a known size up to 512 KiB. Responses are capped at 2 MiB. Plain text and OpenAI function descriptors are supported. Image input, model switching, commands and template replacement are rejected. The smallest of the positive `max_tokens`, `max_completion_tokens` and local output cap wins. A busy request receives HTTP 429. An oversized context may fail.

When using the bundled connector at its default address and model ID, newer clients request a final token report while streaming. The adapter sets `cache_prompt` to false, so a zero cache read is normal. Interrupted streams might have no report. Changing the provider, address or model keeps the server's own behavior.

## Verification and licenses

```sh
.venv/bin/python -IB tests/test_adapter.py
.venv/bin/python -IB tests/holdout/verify.py
.venv/bin/python -IB measurements/score.py
bash tests/run.sh prepare
```

These commands need no model or account. The preparation check exercises the same local-only route and input selection as the notebook trial. It stops before generation, reads no key and reports a nonzero exit code on a failed preparation. With your local instance on port 19648, use `bash tests/run.sh smoke < ~/.config/vey-text/access.key` to exercise the client. Review [the results](measurements/README.md) for scope.

The [pinned llama.cpp source](https://github.com/ggml-org/llama.cpp/tree/7b923e60af99239b876f33c192b736623ab573cf) uses its [MIT license](https://github.com/ggml-org/llama.cpp/blob/7b923e60af99239b876f33c192b736623ab573cf/LICENSE) and has separately attributed components. The 639,446,688-byte [official Qwen3 model](https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/tree/23749fefcc72300e3a2ad315e1317431b06b590a) carries its own [Apache 2.0 license](https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/blob/23749fefcc72300e3a2ad315e1317431b06b590a/LICENSE). The source repository includes neither binary. Review the full applicable upstream and third-party notices before distributing a build.
