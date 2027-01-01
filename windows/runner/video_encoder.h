#ifndef RUNNER_VIDEO_ENCODER_H_
#define RUNNER_VIDEO_ENCODER_H_

#include <windows.h>

#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <wrl/client.h>

#include <cstdint>
#include <string>

// Writes an MP4 (H.264) frame by frame with Media Foundation.
class VideoEncoder {
 public:
  ~VideoEncoder() { Cancel(); }

  // False on Windows editions shipped without the media features ("N").
  static bool Available();

  HRESULT Start(const std::wstring& path, UINT32 width, UINT32 height, UINT32 fps);
  // |rgba| holds one frame, row by row, top to bottom.
  HRESULT Add(const uint8_t* rgba, size_t size);
  HRESULT Finish();
  void Cancel();

 private:
  void Close();

  Microsoft::WRL::ComPtr<IMFSinkWriter> writer_;
  DWORD stream_ = 0;
  UINT32 width_ = 0, height_ = 0, fps_ = 30;
  LONGLONG count_ = 0;
  bool started_ = false;
};

#endif  // RUNNER_VIDEO_ENCODER_H_
