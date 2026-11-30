#include "flutter_window.h"

#include <commdlg.h>
#include <shellapi.h>
#include <shlobj.h>

#include <filesystem>
#include <fstream>
#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr UINT kTrayIconId = 4109;

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int needed = MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                                   static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) return std::wstring();
  std::wstring out(needed, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      out.data(), needed);
  return out;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  int needed = WideCharToMultiByte(CP_UTF8, 0, wide.data(),
                                   static_cast<int>(wide.size()), nullptr, 0,
                                   nullptr, nullptr);
  if (needed <= 0) return std::string();
  std::string out(needed, '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                      out.data(), needed, nullptr, nullptr);
  return out;
}

std::optional<std::vector<uint8_t>> PickImageFileBytes(HWND owner) {
  wchar_t file_buffer[MAX_PATH] = L"";
  OPENFILENAMEW ofn = {};
  ofn.lStructSize = sizeof(ofn);
  ofn.hwndOwner = owner;
  ofn.lpstrFilter = L"Images (*.jpg;*.jpeg;*.png;*.webp)\0*.jpg;*.jpeg;*.png;*.webp\0All Files\0*.*\0";
  ofn.lpstrFile = file_buffer;
  ofn.nMaxFile = MAX_PATH;
  ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;

  if (!GetOpenFileNameW(&ofn)) {
    return std::nullopt;
  }

  std::ifstream input(file_buffer, std::ios::binary | std::ios::ate);
  if (!input.is_open()) {
    return std::nullopt;
  }
  const std::streamsize size = input.tellg();
  if (size <= 0 || size > 25 * 1024 * 1024) {
    return std::nullopt;
  }
  input.seekg(0, std::ios::beg);
  std::vector<uint8_t> bytes(static_cast<size_t>(size));
  if (!input.read(reinterpret_cast<char*>(bytes.data()), size)) {
    return std::nullopt;
  }
  return bytes;
}

std::string GetLocalAppDataSubdir(const std::wstring& leaf) {
  PWSTR raw_path = nullptr;
  if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &raw_path)) ||
      raw_path == nullptr) {
    return "";
  }
  std::filesystem::path dir = std::filesystem::path(raw_path) / L"DeepSky" / leaf;
  CoTaskMemFree(raw_path);
  std::error_code ec;
  std::filesystem::create_directories(dir, ec);
  return WideToUtf8(dir.wstring());
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() { CleanupTrayIcon(); }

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
  RegisterDeepSkyPlatformChannel();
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

void FlutterWindow::RegisterDeepSkyPlatformChannel() {
  platform_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.vectevo.deep_sky/platform",
          &flutter::StandardMethodCodec::GetInstance());

  platform_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        if (method == "ping") {
          result->Success(flutter::EncodableValue("pong"));
          return;
        }
        if (method == "requestNotificationPermission") {
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "showLocalNotification") {
          std::wstring title = L"Deep Sky";
          std::wstring body = L"";
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto title_it = args->find(flutter::EncodableValue("title"));
            if (title_it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&title_it->second)) {
                title = Utf8ToWide(*s);
              }
            }
            auto body_it = args->find(flutter::EncodableValue("body"));
            if (body_it != args->end()) {
              if (const auto* s = std::get_if<std::string>(&body_it->second)) {
                body = Utf8ToWide(*s);
              }
            }
          }
          NOTIFYICONDATAW nid = {};
          nid.cbSize = sizeof(nid);
          nid.hWnd = GetHandle();
          nid.uID = kTrayIconId;
          nid.uFlags = NIF_ICON | NIF_TIP | NIF_INFO;
          nid.hIcon = LoadIcon(nullptr, IDI_APPLICATION);
          wcsncpy_s(nid.szTip, L"Deep Sky", _TRUNCATE);
          wcsncpy_s(nid.szInfoTitle, title.c_str(), _TRUNCATE);
          wcsncpy_s(nid.szInfo, body.c_str(), _TRUNCATE);
          nid.dwInfoFlags = NIIF_INFO;
          BOOL ok = FALSE;
          if (!tray_icon_added_) {
            ok = Shell_NotifyIconW(NIM_ADD, &nid);
            tray_icon_added_ = (ok == TRUE);
          } else {
            ok = Shell_NotifyIconW(NIM_MODIFY, &nid);
          }
          result->Success(flutter::EncodableValue(ok == TRUE));
          return;
        }
        if (method == "pickCountdownCoverPhoto") {
          auto bytes = PickImageFileBytes(GetHandle());
          if (!bytes.has_value()) {
            result->Success(flutter::EncodableValue());
          } else {
            result->Success(flutter::EncodableValue(bytes.value()));
          }
          return;
        }
        if (method == "getBlobCacheRootDir") {
          result->Success(
              flutter::EncodableValue(GetLocalAppDataSubdir(L"blobs_cache")));
          return;
        }
        if (method == "syncCountdownReminders" ||
            method == "clearCountdownReminders" ||
            method == "setQuietHours" ||
            method == "setNotificationLanguage") {
          result->Success();
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::CleanupTrayIcon() {
  if (!tray_icon_added_) return;
  NOTIFYICONDATAW nid = {};
  nid.cbSize = sizeof(nid);
  nid.hWnd = GetHandle();
  nid.uID = kTrayIconId;
  Shell_NotifyIconW(NIM_DELETE, &nid);
  tray_icon_added_ = false;
}

void FlutterWindow::OnDestroy() {
  CleanupTrayIcon();
  platform_channel_.reset();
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
