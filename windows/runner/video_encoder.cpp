#include "video_encoder.h"

#include <codecapi.h>
#include <mferror.h>

using Microsoft::WRL::ComPtr;

#define RETURN_IF_BAD(x)        \
  do {                          \
    const HRESULT hr_ = (x);    \
    if (FAILED(hr_)) return hr_; \
  } while (0)

bool VideoEncoder::Available() {
  // The libraries are delay-loaded: they are checked before the first call.
  for (const wchar_t* name : {L"mfplat.dll", L"mfreadwrite.dll"}) {
    if (!LoadLibraryExW(name, nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32)) return false;
  }
  return true;
}

HRESULT VideoEncoder::Start(const std::wstring& path, UINT32 width, UINT32 height, UINT32 fps) {
  Cancel();
  if (!Available()) return MF_E_NOT_FOUND;
  RETURN_IF_BAD(MFStartup(MF_VERSION, MFSTARTUP_LITE));
  started_ = true;
  width_ = width;
  height_ = height;
  fps_ = fps;
  count_ = 0;

  const auto open = [&](bool hardware) -> HRESULT {
    writer_.Reset();
    ComPtr<IMFAttributes> options;
    RETURN_IF_BAD(MFCreateAttributes(&options, 2));
    RETURN_IF_BAD(options->SetUINT32(MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, hardware));
    RETURN_IF_BAD(MFCreateSinkWriterFromURL(path.c_str(), nullptr, options.Get(), &writer_));

    ComPtr<IMFMediaType> out;
    RETURN_IF_BAD(MFCreateMediaType(&out));
    RETURN_IF_BAD(out->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video));
    RETURN_IF_BAD(out->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_H264));
    RETURN_IF_BAD(out->SetUINT32(MF_MT_AVG_BITRATE, width * height / 6 * fps));
    RETURN_IF_BAD(out->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive));
    RETURN_IF_BAD(out->SetUINT32(MF_MT_MPEG2_PROFILE, eAVEncH264VProfile_High));
    RETURN_IF_BAD(MFSetAttributeSize(out.Get(), MF_MT_FRAME_SIZE, width, height));
    RETURN_IF_BAD(MFSetAttributeRatio(out.Get(), MF_MT_FRAME_RATE, fps, 1));
    RETURN_IF_BAD(MFSetAttributeRatio(out.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1));
    RETURN_IF_BAD(writer_->AddStream(out.Get(), &stream_));

    ComPtr<IMFMediaType> in;
    RETURN_IF_BAD(MFCreateMediaType(&in));
    RETURN_IF_BAD(in->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video));
    RETURN_IF_BAD(in->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_RGB32));
    RETURN_IF_BAD(in->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive));
    // A positive stride means the rows go from top to bottom.
    RETURN_IF_BAD(in->SetUINT32(MF_MT_DEFAULT_STRIDE, width * 4));
    RETURN_IF_BAD(MFSetAttributeSize(in.Get(), MF_MT_FRAME_SIZE, width, height));
    RETURN_IF_BAD(MFSetAttributeRatio(in.Get(), MF_MT_FRAME_RATE, fps, 1));
    RETURN_IF_BAD(MFSetAttributeRatio(in.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1));
    RETURN_IF_BAD(writer_->SetInputMediaType(stream_, in.Get(), nullptr));
    return writer_->BeginWriting();
  };

  // Some graphics drivers refuse the size: the software encoder takes over.
  HRESULT hr = open(true);
  if (FAILED(hr)) hr = open(false);
  if (FAILED(hr)) Close();
  return hr;
}

HRESULT VideoEncoder::Add(const uint8_t* rgba, size_t size) {
  if (!writer_) return E_UNEXPECTED;
  const DWORD bytes = width_ * height_ * 4;
  if (size != bytes) return E_INVALIDARG;
  ComPtr<IMFMediaBuffer> buffer;
  RETURN_IF_BAD(MFCreateMemoryBuffer(bytes, &buffer));
  BYTE* to = nullptr;
  RETURN_IF_BAD(buffer->Lock(&to, nullptr, nullptr));
  for (DWORD i = 0; i < bytes; i += 4) {
    to[i] = rgba[i + 2];
    to[i + 1] = rgba[i + 1];
    to[i + 2] = rgba[i];
    to[i + 3] = 0xFF;
  }
  RETURN_IF_BAD(buffer->Unlock());
  RETURN_IF_BAD(buffer->SetCurrentLength(bytes));
  ComPtr<IMFSample> sample;
  RETURN_IF_BAD(MFCreateSample(&sample));
  RETURN_IF_BAD(sample->AddBuffer(buffer.Get()));
  const LONGLONG from = count_ * 10000000 / fps_, until = (count_ + 1) * 10000000 / fps_;
  RETURN_IF_BAD(sample->SetSampleTime(from));
  RETURN_IF_BAD(sample->SetSampleDuration(until - from));
  ++count_;
  return writer_->WriteSample(stream_, sample.Get());
}

HRESULT VideoEncoder::Finish() {
  if (!writer_) return E_UNEXPECTED;
  const HRESULT hr = writer_->Finalize();
  Close();
  return hr;
}

void VideoEncoder::Cancel() { Close(); }

void VideoEncoder::Close() {
  writer_.Reset();
  if (started_) MFShutdown();
  started_ = false;
}
