#include "flutter_window.h"

#include <cstdio>
#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  video_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "filiation/video",
      &flutter::StandardMethodCodec::GetInstance());
  video_->SetMethodCallHandler([this](const auto& call, auto result) {
    OnVideoCall(call, *result);
  });
  system_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "filiation/system",
      &flutter::StandardMethodCodec::GetInstance());
  system_->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "calm") {
      result->NotImplemented();
      return;
    }
    BOOL animated = TRUE;
    SystemParametersInfo(SPI_GETCLIENTAREAANIMATION, 0, &animated, 0);
    result->Success(flutter::EncodableValue(animated == FALSE));
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnVideoCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    flutter::MethodResult<flutter::EncodableValue>& result) {
  HRESULT hr = E_INVALIDARG;
  const std::string& name = call.method_name();
  if (name == "start") {
    if (!VideoEncoder::Available()) {
      result.Error("absent", "Media Foundation");
      return;
    }
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (args) {
      const auto at = [&](const char* key) -> const flutter::EncodableValue& {
        static const flutter::EncodableValue none;
        const auto it = args->find(flutter::EncodableValue(key));
        return it == args->end() ? none : it->second;
      };
      const auto* path = std::get_if<std::string>(&at("path"));
      const auto* width = std::get_if<int32_t>(&at("width"));
      const auto* height = std::get_if<int32_t>(&at("height"));
      const auto* fps = std::get_if<int32_t>(&at("fps"));
      if (path && width && height && fps) {
        const int n = MultiByteToWideChar(CP_UTF8, 0, path->c_str(), -1, nullptr, 0);
        std::wstring wide(n > 0 ? n - 1 : 0, L'\0');
        MultiByteToWideChar(CP_UTF8, 0, path->c_str(), -1, wide.data(), n);
        hr = encoder_.Start(wide, *width, *height, *fps);
      }
    }
  } else if (name == "frame") {
    const auto* data = std::get_if<std::vector<uint8_t>>(call.arguments());
    if (data) hr = encoder_.Add(data->data(), data->size());
  } else if (name == "finish") {
    hr = encoder_.Finish();
  } else if (name == "cancel") {
    encoder_.Cancel();
    hr = S_OK;
  } else {
    result.NotImplemented();
    return;
  }
  if (SUCCEEDED(hr)) {
    result.Success();
    return;
  }
  char code[16];
  snprintf(code, sizeof(code), "0x%08lX", static_cast<unsigned long>(hr));
  result.Error("video", code);
}

void FlutterWindow::OnDestroy() {
  video_ = nullptr;
  encoder_.Cancel();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
