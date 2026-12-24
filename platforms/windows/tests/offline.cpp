// SPDX-License-Identifier: MIT
// Unattended Windows smoke test. The linked test copy of records.cpp omits
// its production directory() and uses the unique, empty fixture below.
#include "platform.h"
#include "photo.h"
#include "transfer-file.h"
#include <cassert>
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>

#ifdef NDEBUG
#error Vey offline checks require assertions
#endif

namespace vey::windows {
namespace {
fs::path fixture;
struct Scratch {
    Scratch() {
        GUID id{};
        if (FAILED(CoCreateGuid(&id))) throw std::runtime_error("fixture ID");
        wchar_t token[40]{};
        if (!StringFromGUID2(id, token, 40)) throw std::runtime_error("fixture name");
        const fs::path proposed = fs::temp_directory_path() / (std::wstring(L"Vey-Check-") + token);
        if (!fs::create_directory(proposed)) throw std::runtime_error("expected a new test directory");
        fixture = proposed;
        fs::create_directory(fixture / L"records");
    }
    ~Scratch() {
        std::error_code ec;
        if (!fixture.empty()) fs::remove_all(fixture, ec);
        if (ec) std::cerr << "Scratch removal failed\n";
    }
};
} // namespace

fs::path directory() {
    if (fixture.empty()) throw std::runtime_error("no test root");
    return fixture;
}

// All host service requests are forbidden in this fixture.
Response WindowsHost::request(const Request&, const Sink&, const std::atomic_bool&) {
    throw std::runtime_error("unexpected network operation");
}
} // namespace vey::windows

int wmain(int argc, wchar_t** argv) {
    using namespace vey::windows;
    if (argc != 2) return 2;
    const auto input = fs::canonical(argv[1]);
    fs::path previous;
    {
        Scratch scoped;
        previous = directory();
        const std::string value = u8"Example note · 测试 · テスト · 🌿";
        assert(utf8(wide(value)) == value);
        WindowsHost records([](std::string) { throw std::runtime_error("unexpected event"); });
        const auto key = std::string("synthetic_note");
        assert(records.read(key).empty());
        records.write(key, value);
        assert(records.read(key) == value);
        const auto path = directory() / L"records" / wide(key);
        {
            std::ifstream source(path, std::ios::binary);
            const std::string disk((std::istreambuf_iterator<char>(source)),
                                   std::istreambuf_iterator<char>());
            assert(!disk.empty() && disk.find(value) == std::string::npos);
        }
        const std::string replacement("updated\0local", 13);
        records.write(key, replacement);
        assert(records.read(key) == replacement);
        assert(!fs::exists(fs::path(path.wstring() + L".pending")));
        records.erase(key);
        assert(records.read(key).empty() && !fs::exists(path));
        assert(transfer::protectedName(L"Records.veytransfer"));
        assert(!transfer::protectedName(L"Ordinary.md"));
        std::cout << "Windows text, private record roundtrip, replacement and deletion passed.\n";

        const auto image = directory() / wide(u8"图标-確認.png");
        assert(fs::copy_file(input, image));
        const std::string id = "local-artwork";
        const auto item = preparePhoto(id, image);
        assert(item.at("token") == id && item.at("width").get<int>() > 0);
        assert(!item.at("preview").get<std::string>().empty());
        assert(photo::take("different").empty());
        const auto pixels = photo::take(id);
        assert(!pixels.empty() && photo::take(id).empty());
        photo::discard();
        fs::remove(image);
        std::cout << "Windows Imaging Component produced a preview and one-time attachment.\n";
    }
    assert(!fs::exists(previous));
    return 0;
}
