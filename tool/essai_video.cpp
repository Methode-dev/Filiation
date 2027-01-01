// Writes a short film with Filiation's encoder, then reads it back:
// the top must be red, the bottom blue, and no frame may be missing.
#include <propvarutil.h>

#include <cstdio>
#include <vector>

#include "video_encoder.h"

using Microsoft::WRL::ComPtr;

static int Fail(const char* step, HRESULT hr) {
  printf("echec : %s (0x%08lX)\n", step, static_cast<unsigned long>(hr));
  return 1;
}

static int Try(const wchar_t* path, UINT32 w, UINT32 h) {
  constexpr int kFrames = 60;
  std::vector<uint8_t> rgba(static_cast<size_t>(w) * h * 4, 255);
  for (UINT32 y = 0; y < h; ++y) {
    for (UINT32 x = 0; x < w; ++x) {
      uint8_t* p = &rgba[(static_cast<size_t>(y) * w + x) * 4];
      p[0] = y < h / 2 ? 255 : 0;
      p[1] = 0;
      p[2] = y < h / 2 ? 0 : 255;
    }
  }
  VideoEncoder encoder;
  HRESULT hr = encoder.Start(path, w, h, 30);
  if (FAILED(hr)) return Fail("start", hr);
  for (int i = 0; i < kFrames; ++i) {
    hr = encoder.Add(rgba.data(), rgba.size());
    if (FAILED(hr)) return Fail("frame", hr);
  }
  hr = encoder.Finish();
  if (FAILED(hr)) return Fail("finish", hr);

  hr = MFStartup(MF_VERSION, MFSTARTUP_LITE);
  if (FAILED(hr)) return Fail("MFStartup", hr);
  ComPtr<IMFAttributes> options;
  MFCreateAttributes(&options, 1);
  options->SetUINT32(MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING, TRUE);
  ComPtr<IMFSourceReader> reader;
  hr = MFCreateSourceReaderFromURL(path, options.Get(), &reader);
  if (FAILED(hr)) return Fail("open", hr);
  ComPtr<IMFMediaType> type;
  MFCreateMediaType(&type);
  type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
  type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_RGB32);
  const DWORD video = static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM);
  hr = reader->SetCurrentMediaType(video, nullptr, type.Get());
  if (FAILED(hr)) return Fail("RGB32", hr);
  int n = 0;
  bool colours = false;
  for (;;) {
    DWORD flags = 0;
    ComPtr<IMFSample> sample;
    hr = reader->ReadSample(video, 0, nullptr, &flags, nullptr, &sample);
    if (FAILED(hr)) return Fail("read", hr);
    if (sample && n++ == kFrames / 2) {
      ComPtr<IMFMediaBuffer> buffer;
      sample->ConvertToContiguousBuffer(&buffer);
      BYTE* d = nullptr;
      DWORD size = 0;
      buffer->Lock(&d, nullptr, &size);
      const size_t row = static_cast<size_t>(w) * 4, top = row * (h / 8) + row / 2 / 4 * 4, bottom = row * (h - h / 8) + row / 2 / 4 * 4;
      if (size > bottom + 3) colours = d[top + 2] > 200 && d[top] < 60 && d[bottom] > 200 && d[bottom + 2] < 60;
      printf("haut %d %d %d, bas %d %d %d\n", d[top + 2], d[top + 1], d[top], d[bottom + 2], d[bottom + 1], d[bottom]);
      buffer->Unlock();
    }
    if (flags & MF_SOURCE_READERF_ENDOFSTREAM) break;
  }
  printf("%u x %u : %d images\n", w, h, n);
  return colours && n == kFrames ? 0 : Fail("images ou couleurs", E_FAIL);
}

int wmain(int argc, wchar_t** argv) {
  if (argc < 2) return 2;
  if (FAILED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED))) return 2;
  const int wide = Try(argv[1], 1920, 1080), square = Try(argv[1], 1080, 1080);
  return wide || square;
}
