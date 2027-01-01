#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

#include "video_encoder.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Writes the video frames sent by Dart.
  void OnVideoCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                   flutter::MethodResult<flutter::EncodableValue>& result);
  VideoEncoder encoder_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> video_;

  // Tells Dart whether Windows asks for fewer animations.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> system_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
