# Connecting a model on this device

A local conversation uses a service on the same device as Vey. The service chooses how it runs inference. A process listening on a loopback port can forward data elsewhere. Check the service itself and use a dedicated key. Never paste an account token, a proxy URL or an internal activation code into a local text field.

## Make a connection

1. Start your model server. The [Mac example](../examples/local-text/README.md) runs Qwen3 0.6B locally and accepts text. It requires a separate download and a private token.
2. In Vey, open **Plugins**, find **Vey Local Text** under **Vey official**, and install it. Choose **Configure a connection** if the editor is closed. The catalog contains an adapter description. It cannot start a process or install code.
3. On a Mac with the example running, use `openai`, root `http://127.0.0.1:19648/v1`, model `vey-local`, and the separate local key. The Mac file picker accepts a user-selected `access.key` or `LocalChat.txt` for that exact address. It reads the file once. The saved key goes into this device's Keychain. There is no reason to grant access to a whole folder.
4. Save, then start a new conversation and choose the local service. Ask a short question, check the first recipient and review the answer. The example has an 8,192-token window and caps its replies at 2,048 tokens. It makes mistakes on short factual lookups. See [measured results](../examples/local-text/measurements/README.md).
5. Stop the model process when finished. Editing or deleting a connection does not stop an independent process.

## Reasoning and cache indicators

The bundled Mac example runs in non-thinking mode and disables prompt reuse. A zero cache-read count is expected with this example. It has a 2,048-token maximum output and does not receive a native reasoning parameter. When the history, tools and notes are the same, several slider positions can produce identical requests. Max adds an instruction about checking alternatives. A correct answer is not guaranteed by the setting.

## Ports and capabilities

| Platform | Supported route for this connector | Notes |
| --- | --- | --- |
| macOS, iPhone and iPad | HTTP or HTTPS on `127.0.0.1` with a port and `/v1` | The example runs on an Apple Silicon Mac. A phone's loopback address always refers to that phone. |
| Windows | HTTP or HTTPS on `127.0.0.1` with a port | Use a compatible server on that PC. The Windows app sends to the Chat Completions path. |
| Android | HTTPS on `127.0.0.1` with a port | The server needs a trusted certificate valid for the numeric address. Cleartext remains disabled. |

The service in the Mac example is not exposed to another device. Do not publish its plain HTTP port. A remote model, even on another computer in the same home, uses a separate network configuration.

## What changes in a local conversation

- Vey disables online fallback, proxy routing, remote search, MCP discovery, online voice services and automatic external memory processing for this turn. Switching the global fallback preference cannot override this. Explicitly enabled saved notes or document passages may still go to the local model.
- A local turn marks its conversation and branches. Start a new chat to use a different online destination. Deleting a local connection cannot turn the saved conversation into an online one. If needed, select another enabled local service.
- To prevent loss of the local-only setting on older recipients, these chats are excluded from nearby sharing and the current encrypted transfer format. Copying text or explicitly exporting a file can still move content out of Vey. A local chat can be saved to history. A temporary chat is a separate choice.
- Apple devices can use on-device dictation and installed system voices if available. A missing language or unavailable voice can stop that operation. The browser-based clients disable microphone and speech actions for the local model. Local tools are limited. The example starts with tools disabled on Apple devices.
- The client can still contact another service when you deliberately leave chat to refresh a catalog, test a connection, share or use an independent feature. Inspect each destination before proceeding.

## Multiple repositories

A connector's identity is the combination of its repository and its ID. A second publisher can reuse a name without updating another installation. Vey uses a shared C++ reader to reject ambiguous JSON keys, extra fields, unknown formats, malformed versions and invalid labels. Only a newer version of the same adapter is eligible for the normal update action. Removing a connector disables the corresponding routes. Review the service list separately to remove saved credentials.

Both official mirrors serve the [same static index](https://github.com/wxen/vey-plugins/blob/main/index.json). GitHub is tried first and Gitee is the alternative. To publish your own directory, follow the [catalog contract](https://github.com/wxen/vey-plugins/blob/main/docs/catalog.md). Store a private catalog token separately from the model credential. Testing a gateway connection only discovers available resources. No live Sub2API account is distributed with Vey.
