# Vey support

For questions or defects, [open a public issue](https://github.com/wxen/Vey/issues/new). Provide your OS version, Vey build, service format, a short description and a synthetic reproduction. Keep account details, authentication material, provider URLs with credentials, documents and full logs private. See [security reporting](SECURITY.md) for confidential issues.

| Symptom | What to check |
| --- | --- |
| No models on first launch | Open Settings → Services. Choose the provider format and enter its API root, model ID and your own key. A consumer chat subscription may not include API access. |
| The key is rejected | Confirm that the destination belongs to the intended provider. Check model permission and quota. Re-enter the key when the destination changes. |
| Proxy connection failed | Check the separate HTTPS proxy URL and authorization. Test using a harmless request. A direct retry reveals your source IP and is off by default. |
| Speech is unavailable | Check system permission, microphone access, installed language and voice packs. Local recognition can be unavailable for a particular language. |
| An online directory cannot refresh | Confirm DNS and Internet access. The built-in directory is an offline copy. Installing its Sub2API adapter does not provision a server. |
| Windows opens a blank window | Check that Microsoft Edge WebView2 Evergreen is installed, update it through Microsoft, then reopen Vey. Keep all portable package files together. |
| A reply stopped | Check the last accepted text before retrying. A provider may charge for an interrupted request. Verify external actions independently before issuing them again. |

See [platform coverage](docs/platforms.md) and [privacy](PRIVACY.md).
