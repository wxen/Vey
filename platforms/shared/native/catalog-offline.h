// Generated from a reviewed Vey profile-1 index. SHA-256 dc9daa2e1950abcdce3cda969aeb174520bc1f8ba4f4078c8bcbae7c24d8ebc2
#pragma once
namespace vey::catalog {
inline constexpr char offline[] = R"VEY_CATALOG({
  "schema": 1,
  "plugins": [
    {
      "id": "local-text",
      "name": "Vey Local Text",
      "version": "1.0.0",
      "kind": "model-provider",
      "adapter": "openai",
      "description": {
        "en": "Connect a text service you have started on this device. Enter its loopback API root and dedicated key. The connector does not install a model.",
        "zh": "连接已在这台设备上启动的文字服务，填写本机回环地址和独立密钥。连接器不安装模型。",
        "ja": "この端末で起動したテキストサービスに接続します。ループバックの API URL と専用キーを入力してください。モデルはインストールされません。"
      }
    },
    {
      "id": "sub2api",
      "name": "Sub2API",
      "version": "1.0.0",
      "kind": "model-provider",
      "adapter": "sub2api",
      "description": {
        "en": "Use your own Sub2API gateway. Check usage, choose models and set fallback routes.",
        "zh": "接入自己的 Sub2API 网关，查看用量、选择模型并设置备用路由。",
        "ja": "自分の Sub2API ゲートウェイに接続して、使用量、モデル、予備の経路を管理します。"
      }
    }
  ]
}
)VEY_CATALOG";
} // namespace vey::catalog
