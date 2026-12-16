#include "device.h"
#include <wincrypt.h>
#include <shlobj.h>
#include <commdlg.h>
#include <algorithm>
#include <cmath>
#include <utility>
#include "utils.h"

using V = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using Bytes = std::vector<uint8_t>;

static std::wstring Wide(const std::string& value) {
  int n = MultiByteToWideChar(CP_UTF8, 0, value.c_str(), -1, nullptr, 0);
  std::wstring result(n, L'\0');
  if (n > 0) MultiByteToWideChar(CP_UTF8, 0, value.c_str(), -1, result.data(), n);
  return result;
}

Device::Device(flutter::BinaryMessenger* messenger, HWND parent)
    : channel_(messenger, "cn.wordflow/device", &flutter::StandardMethodCodec::GetInstance()) {
  DragAcceptFiles(parent, TRUE);
  channel_.SetMethodCallHandler([this, parent](const auto& method, auto result) {
    const std::string& name = method.method_name();
    if (name == "home") {
      PWSTR path = nullptr;
      if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &path))) {
        result->Error("home", "LocalAppData unavailable"); return;
      }
      auto root = Utf8FromUtf16(path) + "\\WordFlow";
      CoTaskMemFree(path);
      result->Success(V(root));
    } else if (name == "seal" || name == "unseal") {
      // DPAPI 密文只能由同一 Windows 用户解密。私钥由系统管理。
      const auto& bytes = std::get<Bytes>(*method.arguments());
      DATA_BLOB in{static_cast<DWORD>(bytes.size()), const_cast<BYTE*>(bytes.data())};
      DATA_BLOB out{};
      BOOL ok = name == "seal"
          ? CryptProtectData(&in, L"WordFlow", nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out)
          : CryptUnprotectData(&in, nullptr, nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out);
      if (!ok) { result->Error("vault", "DPAPI error"); return; }
      Bytes copy(out.pbData, out.pbData + out.cbData);
      SecureZeroMemory(out.pbData, out.cbData);
      LocalFree(out.pbData);
      result->Success(V(std::move(copy)));
    } else if (name == "open" || name == "save") {
      std::vector<wchar_t> path(32768);
      OPENFILENAMEW file{};
      file.lStructSize = sizeof(file);
      file.hwndOwner = parent;
      file.lpstrFile = path.data();
      file.nMaxFile = static_cast<DWORD>(path.size());
      file.lpstrFilter = L"\u8bcd\u9022\0*.xlsx;*.csv;*.txt;*.json;*.wfb;*.pem\0All files\0*.*\0\0";
      file.Flags = OFN_EXPLORER | OFN_NOCHANGEDIR | OFN_PATHMUSTEXIST;
      BOOL ok;
      if (name == "open") {
        file.Flags |= OFN_FILEMUSTEXIST;
        ok = GetOpenFileNameW(&file);
      } else {
        const auto& args = std::get<Map>(*method.arguments());
        auto initial = Wide(std::get<std::string>(args.at(V("name"))));
        wcscpy_s(path.data(), path.size(), initial.c_str());
        auto extension = wcsrchr(initial.c_str(), L'.');
        if (extension) file.lpstrDefExt = extension + 1;
        file.Flags |= OFN_OVERWRITEPROMPT;
        ok = GetSaveFileNameW(&file);
      }
      if (ok) result->Success(V(Utf8FromUtf16(path.data())));
      else if (CommDlgExtendedError()) result->Error("picker", "File dialog unavailable");
      else result->Success();
    } else if (name == "say") {
      const auto& args = std::get<Map>(*method.arguments());
      result->Success(V(Speak(std::get<std::string>(args.at(V("text"))),
                              std::get<std::string>(args.at(V("voice"))),
                              std::get<double>(args.at(V("rate"))))));
    } else if (name == "stop") {
      if (speech_) speech_->Speak(nullptr, SPF_PURGEBEFORESPEAK, nullptr);
      result->Success();
    } else result->NotImplemented();
  });
}

void Device::Drop(HDROP drop) {
  std::vector<wchar_t> path(32768);
  if (DragQueryFileW(drop, 0, path.data(), static_cast<UINT>(path.size()))) {
    channel_.InvokeMethod("drop", std::make_unique<V>(Utf8FromUtf16(path.data())));
  }
  DragFinish(drop);
}

bool Device::Speak(const std::string& text, const std::string& locale, double rate) {
  using Microsoft::WRL::ComPtr;
  if (!speech_ && FAILED(CoCreateInstance(CLSID_SpVoice, nullptr, CLSCTX_INPROC_SERVER,
      IID_PPV_ARGS(speech_.GetAddressOf())))) return false;
  ComPtr<ISpObjectTokenCategory> category;
  if (FAILED(CoCreateInstance(CLSID_SpObjectTokenCategory, nullptr, CLSCTX_INPROC_SERVER,
      IID_PPV_ARGS(category.GetAddressOf())))) return false;
  if (FAILED(category->SetId(SPCAT_VOICES, FALSE))) return false;
  ComPtr<IEnumSpObjectTokens> voices;
  if (FAILED(category->EnumTokens(locale == "en-GB" ? L"Language=809" : L"Language=409",
      nullptr, voices.GetAddressOf()))) return false;
  ComPtr<ISpObjectToken> voice;
  if (voices->Next(1, voice.GetAddressOf(), nullptr) != S_OK) return false;
  if (FAILED(speech_->SetVoice(voice.Get()))) return false;
  speech_->SetRate(static_cast<long>(std::round((rate - 1.0) * 6)));
  return SUCCEEDED(speech_->Speak(Wide(text).c_str(), SPF_ASYNC | SPF_PURGEBEFORESPEAK | SPF_IS_NOT_XML, nullptr));
}
