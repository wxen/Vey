# Product follow-ups · user testing

These observations came from use. Compare the same action on each platform before changing it.

## 1.4.1 follow-up

- The Apple connector can open the configured Sub2API key page. [Sign-in research](provider-sign-in.md) distinguishes the gateway, the optional OpenAI plan authorization and Claude API credentials. No browser credentials are imported.
- [Inline Canvas](../tests/apple-canvas/README.md) recognizes complete HTML in ordinary completed assistant replies on Apple. Multi-source selection preserves the original text. Execution stays under the user's control.
- Apple users can now keep a draft and open voice chat from the plus menu or Voice and input. The current reply's speaker also stops a pending or active reading. The optional automatic setting remains off initially. The [voice guide](voice.md) shows the tested paths.
- The [media comparison](../tests/media-routing/README.md) and [multilingual selection panels](https://github.com/wxen/mcp-tools-sdk/tree/0f6dc3b60eec6761260c4c63cf3c97b04e500f87/tests/selection) confirm an improvement and remaining misses. A [public web exercise](../tests/apple-built-in-web/README.md) separately checks host access to the web without a configured search key. Tool use by a model still varies.

## Original observations and remaining tests

| Area | Current observation | Follow-up and acceptance evidence |
| --- | --- | --- |
| Sub2API onboarding | The connector can use an existing gateway. Users still need to know what to configure. | Investigate provider-supported sign-in and the gateway's authorized account-link flow separately for ChatGPT and Claude. Open the system browser, name the recipient, require user approval and accept only a documented return flow. Do not read credentials, cookies or sessions from another browser or client. Provide a clear return to Vey, cancellation, account status and disconnection. Test with a mock account, then an authorized test tenant if available. |
| Real-time conversations | Apple separates the microphone and the waveform action. Visibility depends on composer state. The other hosts do not expose the same live client. | Test discoverability with an empty composer, a draft, local chat, temporary chat, missing model, no microphone permission and a live service. Explain the difference between dictation, turn taking and full duplex. |
| Web capability | A model can claim it cannot browse even when the host can search. Discovery, model use and service availability are different failure modes. | Inspect the schemas actually sent, calls made, declines, outages and final citations. Offer an on-device search client and page reader where feasible. Distinguish local processing, network retrieval and truly offline saved-document search. Do not silently change the recipient on failure. |
| Assistant identity | The app mark and the identity of a reply are separate settings. | Compare the application icon as a default assistant avatar with a user-selected local image and a hidden avatar. Test replacement, removal and model identification. Do not change the launcher icon to edit an avatar. |
| Canvas and artifacts | The Apple message view recognizes a limited HTML fence and exposes a Canvas action. The composer also has an explicit mode. | Detect complete renderable outputs in ordinary replies, offer an inline preview or file card and keep the source accessible. Handle mixed prose, multiple blocks, incomplete streams, updates, export and reopening. Keep scripts, network and file access under explicit user control. |
| Reading playback | Apple has a read action plus a separate stop command in the overflow menu. | Make the same message button show and stop active playback. Test quick taps, a different message, completion, an interruption, leaving the conversation, accessibility and failure of an optional network speech provider. |
| Automatic reading | Apple already includes **Settings → Voice and input → Read replies aloud**. | Check whether users find it. Keep it optional and off by default. Verify the local voice path, temporary mode, nontext replies and cross-platform coverage. |
| Reasoning levels | Five general positions exist. Actual provider fields vary. | Check each exact model and API against official field values. Show additional supported controls only where the serialized requests are distinct. Explain fallback mappings and compare cost and quality at matched inputs. |
| Parent and child agents | Deep research supports one to three separate analyses followed by synthesis. It is not a generic parallel switch for ordinary chat. | Make the current plan discoverable. Assess explicit single-agent, parallel, adversarial review and synthesis options, including cancellation, error visibility, independent inputs, tool and cost limits. |
| Evidence of added value | Existing controlled studies include ties, regressions and failures. | Separate equal-model comparisons from complementary capabilities. Follow the [evaluation plan](aggregation-evaluation.md). |

Related work includes the [web study](web-capabilities.md), [document and interactive output study](on-device-documents.md) and [research controls](research-plans.md).
