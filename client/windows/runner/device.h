#pragma once
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <shellapi.h>
#include <sapi.h>
#include <wrl/client.h>
#include <memory>

class Device {
 public:
  Device(flutter::BinaryMessenger* messenger, HWND parent);
  void Drop(HDROP drop);
 private:
  bool Speak(const std::string& text, const std::string& locale, double rate);
  Microsoft::WRL::ComPtr<ISpVoice> speech_;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
};
