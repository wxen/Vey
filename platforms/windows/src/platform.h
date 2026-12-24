// SPDX-License-Identifier: MIT
#pragma once
#include "engine.h"

#ifndef NOMINMAX
#define NOMINMAX
#endif
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wrl/client.h>
#include <filesystem>

namespace vey::windows {
using namespace vey::client;
namespace fs = std::filesystem;
using Microsoft::WRL::ComPtr;

std::wstring wide(std::string_view text);
std::string utf8(std::wstring_view text);
fs::path directory();
fs::path executableDir();
fs::path selectPhoto(HWND owner);
Json preparePhoto(const std::string& token,const fs::path& path);
void clipboard(HWND owner, const std::string& text);
std::string selectFile(HWND owner, bool writing, const std::string& text, bool encrypted = false);

class WindowsHost final : public Host {
public:
    using Callback = std::function<void(std::string)>;
    explicit WindowsHost(Callback send) : send(std::move(send)) {}
    bool localHTTP() const override {return true;}
    Bytes read(const std::string& name) override;
    void write(const std::string& name, const Bytes& bytes) override;
    void erase(const std::string& name) override;
    void emit(const Json& value) override {send(value.dump());}
    Response request(const Request& req, const Sink& sink, const std::atomic_bool& cancelled) override;
private:
    Callback send;
};
} // namespace vey::windows
