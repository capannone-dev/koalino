// Implements Koalino's Windows desktop integration (#223); see desktop_integration.h.
//
// Single instance: a session-local named mutex. A second launch finds the running window by its
// class and title and sends its arguments, joined by newlines, in a WM_COPYDATA message.
// Window state: the result of GetWindowPlacement, stored as a binary registry value, restored
// only when its rectangle still touches a monitor.
#include "desktop_integration.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <propkey.h>
#include <propvarutil.h>
#include <shellapi.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include "resource.h"

#include <algorithm>
#include <cmath>
#include <cwchar>
#include <vector>
#include <sstream>

namespace desktop_integration {
namespace {

// The lock that marks the running copy; "Local\" keeps it per session.
constexpr wchar_t kInstanceMutexName[] =
    L"Local\\io.github.capannone_dev.koalino.instance";
// The runner's window class (win32_window.cpp) and title (main.cpp).
constexpr wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";
constexpr wchar_t kWindowTitle[] = L"Koalino";
// Tags our WM_COPYDATA so other senders are ignored ("KOAL").
constexpr ULONG_PTR kCopyDataTag = 0x4B4F414C;
// Where the window's placement is kept.
constexpr wchar_t kRegistryKey[] = L"Software\\Koalino";
constexpr wchar_t kPlacementValue[] = L"WindowPlacement";
// Logical sizes, matching the Linux runner.
constexpr int kMinimumWidth = 720;
constexpr int kMinimumHeight = 520;
constexpr int kDefaultWidth = 1280;
constexpr int kDefaultHeight = 820;

// Windows 11's title bar colour attribute (#228); older systems ignore it.
constexpr DWORD kCaptionColorAttribute = 35;
// The light or dark title bar text and buttons.
constexpr DWORD kImmersiveDarkModeAttribute = 20;

// Reads Windows' accent colour (#228) from the value the Settings app keeps for the window
// manager: a DWORD in 0xAABBGGRR order.
//
// Outputs: The colour as 0xFFRRGGBB, or -1 when there is none. Side effects: Reads the registry.
int64_t ReadAccentColor() {
  DWORD abgr = 0;
  DWORD size = sizeof(abgr);
  if (::RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\DWM",
                     L"AccentColor", RRF_RT_REG_DWORD, nullptr, &abgr,
                     &size) != ERROR_SUCCESS) {
    return -1;
  }
  const int64_t red = abgr & 0xFF;
  const int64_t green = (abgr >> 8) & 0xFF;
  const int64_t blue = (abgr >> 16) & 0xFF;
  return (int64_t{0xFF} << 24) | (red << 16) | (green << 8) | blue;
}

// Puts "New recording" in the taskbar icon's Jump List (#228): a task that starts Koalino with
// `--record`, which a running copy receives as a command (#223).
//
// Inputs: The task's label, in the app's language. Side effects: Replaces the app's Jump List
// tasks; a failure leaves the list as it was.
void SetJumpListTasks(const std::wstring& label) {
  using Microsoft::WRL::ComPtr;
  ComPtr<ICustomDestinationList> list;
  if (FAILED(::CoCreateInstance(CLSID_DestinationList, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&list)))) {
    return;
  }
  UINT slots = 0;
  ComPtr<IObjectArray> removed;
  if (FAILED(list->BeginList(&slots, IID_PPV_ARGS(&removed)))) return;
  ComPtr<IObjectCollection> tasks;
  ComPtr<IShellLinkW> link;
  if (FAILED(::CoCreateInstance(CLSID_EnumerableObjectCollection, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&tasks))) ||
      FAILED(::CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&link)))) {
    list->AbortList();
    return;
  }
  wchar_t executable[MAX_PATH] = {};
  ::GetModuleFileNameW(nullptr, executable, MAX_PATH);
  link->SetPath(executable);
  link->SetArguments(L"--record");
  link->SetIconLocation(executable, 0);
  ComPtr<IPropertyStore> properties;
  PROPVARIANT title;
  if (FAILED(link.As(&properties)) ||
      FAILED(::InitPropVariantFromString(label.c_str(), &title))) {
    list->AbortList();
    return;
  }
  properties->SetValue(PKEY_Title, title);
  properties->Commit();
  ::PropVariantClear(&title);
  tasks->AddObject(link.Get());
  ComPtr<IObjectArray> array;
  if (FAILED(tasks.As(&array)) || FAILED(list->AddUserTasks(array.Get()))) {
    list->AbortList();
    return;
  }
  list->CommitList();
}

// The tray icon's callback message and id (#226).
constexpr UINT kTrayMessage = WM_APP + 0x4B;
constexpr UINT kTrayId = 1;
// The tray menu's items, and the commands they send.
constexpr UINT kMenuShow = 0x4B01;
constexpr UINT kMenuRecord = 0x4B02;
constexpr UINT kMenuPauseOrResume = 0x4B03;
constexpr UINT kMenuStop = 0x4B04;
constexpr UINT kMenuMark = 0x4B05;
constexpr UINT kMenuQuit = 0x4B06;

// UTF-8 to UTF-16.
std::wstring Widen(const std::string& text) {
  if (text.empty()) {
    return std::wstring();
  }
  const int length = ::MultiByteToWideChar(CP_UTF8, 0, text.data(),
                                           static_cast<int>(text.size()), nullptr, 0);
  std::wstring wide(length, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                        wide.data(), length);
  return wide;
}

// The app's icon at the notification area's size, with a dot of `color` at its lower right
// (or none when `dot` is false). Outputs: A new icon (destroy it), or null.
HICON TrayIcon(bool dot, COLORREF color) {
  const int size = ::GetSystemMetrics(SM_CXSMICON);
  HICON app = static_cast<HICON>(::LoadImageW(::GetModuleHandleW(nullptr),
                                              MAKEINTRESOURCEW(IDI_APP_ICON),
                                              IMAGE_ICON, size, size, 0));
  if (app == nullptr || !dot) {
    return app;
  }
  ICONINFO info{};
  if (!::GetIconInfo(app, &info) || info.hbmColor == nullptr) {
    return app;
  }
  BITMAPINFO format{};
  format.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  format.bmiHeader.biWidth = size;
  format.bmiHeader.biHeight = -size;  // Top-down rows.
  format.bmiHeader.biPlanes = 1;
  format.bmiHeader.biBitCount = 32;
  format.bmiHeader.biCompression = BI_RGB;
  std::vector<UINT32> pixels(static_cast<size_t>(size) * size);
  HDC screen = ::GetDC(nullptr);
  const bool read = ::GetDIBits(screen, info.hbmColor, 0, size, pixels.data(),
                                &format, DIB_RGB_COLORS) != 0;
  HICON dotted = nullptr;
  if (read) {
    // A white ring and a coloured dot, drawn into the pixels with full alpha.
    const double centre = size * 0.72;
    const double outer = size * 0.27;
    const double inner = size * 0.21;
    const UINT32 dot_pixel = 0xFF000000 | (GetRValue(color) << 16) |
                             (GetGValue(color) << 8) | GetBValue(color);
    for (int y = 0; y < size; y++) {
      for (int x = 0; x < size; x++) {
        const double dx = x + 0.5 - centre;
        const double dy = y + 0.5 - centre;
        const double distance = std::sqrt(dx * dx + dy * dy);
        if (distance <= inner) {
          pixels[static_cast<size_t>(y) * size + x] = dot_pixel;
        } else if (distance <= outer) {
          pixels[static_cast<size_t>(y) * size + x] = 0xFFFFFFFF;
        }
      }
    }
    HBITMAP color_bitmap = ::CreateDIBitmap(screen, &format.bmiHeader, CBM_INIT,
                                            pixels.data(), &format, DIB_RGB_COLORS);
    // An all-opaque mask: the colour bitmap's alpha decides.
    std::vector<BYTE> mask_bits(static_cast<size_t>((size + 15) / 16 * 2) * size, 0);
    HBITMAP mask = ::CreateBitmap(size, size, 1, 1, mask_bits.data());
    ICONINFO dotted_info{TRUE, 0, 0, mask, color_bitmap};
    dotted = ::CreateIconIndirect(&dotted_info);
    ::DeleteObject(color_bitmap);
    ::DeleteObject(mask);
  }
  ::ReleaseDC(nullptr, screen);
  ::DeleteObject(info.hbmColor);
  ::DeleteObject(info.hbmMask);
  if (dotted == nullptr) {
    return app;
  }
  ::DestroyIcon(app);
  return dotted;
}

// The command an argument stands for, or an empty string.
std::string CommandForArgument(const std::string& argument) {
  if (argument == "--record") {
    return "record";
  }
  return std::string();
}

// The window's scale factor (1.0 at 96 DPI).
double ScaleFor(HWND window) {
  const UINT dpi = ::GetDpiForWindow(window);
  return dpi == 0 ? 1.0 : dpi / 96.0;
}

}  // namespace

bool ClaimSingleInstance(const std::vector<std::string>& arguments) {
  // Deliberately never closed: the lock lasts as long as this process.
  HANDLE mutex = ::CreateMutexW(nullptr, FALSE, kInstanceMutexName);
  if (mutex == nullptr || ::GetLastError() != ERROR_ALREADY_EXISTS) {
    return true;
  }
  HWND running = ::FindWindowW(kWindowClassName, kWindowTitle);
  if (running == nullptr) {
    // The other copy is still starting or closing: let this one run rather than do nothing.
    return true;
  }
  std::string joined;
  for (const std::string& argument : arguments) {
    joined += argument;
    joined += '\n';
  }
  COPYDATASTRUCT data{};
  data.dwData = kCopyDataTag;
  data.cbData = static_cast<DWORD>(joined.size());
  data.lpData = joined.empty() ? nullptr : joined.data();
  DWORD running_process = 0;
  ::GetWindowThreadProcessId(running, &running_process);
  // Lets the running copy take the foreground, which Windows otherwise refuses it.
  ::AllowSetForegroundWindow(running_process);
  DWORD_PTR ignored = 0;
  ::SendMessageTimeoutW(running, WM_COPYDATA, 0,
                        reinterpret_cast<LPARAM>(&data), SMTO_ABORTIFHUNG, 5000,
                        &ignored);
  return false;
}

bool RestorePlacement(HWND window) {
  WINDOWPLACEMENT placement{};
  DWORD size = sizeof(placement);
  const LSTATUS status = ::RegGetValueW(HKEY_CURRENT_USER, kRegistryKey,
                                        kPlacementValue, RRF_RT_REG_BINARY,
                                        nullptr, &placement, &size);
  if (status == ERROR_SUCCESS && size == sizeof(placement) &&
      placement.length == sizeof(placement) &&
      ::MonitorFromRect(&placement.rcNormalPosition, MONITOR_DEFAULTTONULL) !=
          nullptr) {
    const bool maximized = placement.showCmd == SW_SHOWMAXIMIZED;
    // Placed while hidden; the first frame shows it (flutter_window.cpp).
    placement.showCmd = SW_HIDE;
    placement.flags = 0;
    ::SetWindowPlacement(window, &placement);
    return maximized;
  }
  // First run, or the monitor is gone: centre a comfortable size on the work area.
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (!::GetMonitorInfoW(::MonitorFromWindow(window, MONITOR_DEFAULTTOPRIMARY),
                         &monitor)) {
    return false;
  }
  const RECT& work = monitor.rcWork;
  const int work_width = work.right - work.left;
  const int work_height = work.bottom - work.top;
  const double scale = ScaleFor(window);
  const int width = std::min(static_cast<int>(kDefaultWidth * scale),
                             work_width * 9 / 10);
  const int height = std::min(static_cast<int>(kDefaultHeight * scale),
                              work_height * 9 / 10);
  ::SetWindowPos(window, nullptr, work.left + (work_width - width) / 2,
                 work.top + (work_height - height) / 2, width, height,
                 SWP_NOZORDER | SWP_NOACTIVATE);
  return false;
}

void SavePlacement(HWND window) {
  WINDOWPLACEMENT placement{};
  placement.length = sizeof(placement);
  if (!::GetWindowPlacement(window, &placement)) {
    return;
  }
  // A minimised window reopens as it was before (normal or maximised).
  if (placement.showCmd == SW_SHOWMINIMIZED || placement.showCmd == SW_MINIMIZE) {
    placement.showCmd = (placement.flags & WPF_RESTORETOMAXIMIZED) != 0
                            ? SW_SHOWMAXIMIZED
                            : SW_SHOWNORMAL;
  }
  ::RegSetKeyValueW(HKEY_CURRENT_USER, kRegistryKey, kPlacementValue,
                    REG_BINARY, &placement, sizeof(placement));
}

void ApplyMinimumSize(HWND window, MINMAXINFO* info) {
  const double scale = ScaleFor(window);
  info->ptMinTrackSize.x = static_cast<LONG>(kMinimumWidth * scale);
  info->ptMinTrackSize.y = static_cast<LONG>(kMinimumHeight * scale);
}

DesktopChannel::DesktopChannel(flutter::BinaryMessenger* messenger, HWND window,
                               const std::vector<std::string>& arguments)
    : window_(window),
      channel_(std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "koalino/desktop",
          &flutter::StandardMethodCodec::GetInstance())) {
  AddArguments(arguments);
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        if (method == "ready") {
          dart_ready_ = true;
          flutter::EncodableList commands;
          for (const std::string& command : pending_) {
            commands.emplace_back(command);
          }
          pending_.clear();
          result->Success(flutter::EncodableValue(commands));
        } else if (method == "minimize") {
          ::ShowWindow(window_, SW_MINIMIZE);
          result->Success();
        } else if (method == "show") {
          Raise();
          result->Success();
        } else if (method == "setTray") {
          if (const auto* arguments =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            UpdateTray(*arguments);
          }
          result->Success();
        } else if (method == "trayHost") {
          // Windows always has a notification area.
          result->Success(flutter::EncodableValue(true));
        } else if (method == "inhibitSleep") {
          if (const auto* inhibit = std::get_if<bool>(call.arguments())) {
            InhibitSleep(*inhibit);
          }
          result->Success();
        } else if (method == "setBackgroundColor") {
          // The Flutter view covers the whole client area; on Windows 11 the title bar takes the
          // app's surface colour (#228), and its text and buttons the app's light or dark
          // theme (#230), which the owner may set apart from Windows'.
          int64_t argb = -1;
          if (const auto* narrow = std::get_if<int32_t>(call.arguments())) {
            argb = static_cast<uint32_t>(*narrow);
          } else if (const auto* wide = std::get_if<int64_t>(call.arguments())) {
            argb = *wide;
          }
          if (argb >= 0) {
            const DWORD value = static_cast<DWORD>(argb);
            const int red = (value >> 16) & 0xFF;
            const int green = (value >> 8) & 0xFF;
            const int blue = value & 0xFF;
            COLORREF caption = RGB(red, green, blue);
            ::DwmSetWindowAttribute(window_, kCaptionColorAttribute, &caption,
                                    sizeof(caption));
            BOOL dark = (0.2126 * red + 0.7152 * green + 0.0722 * blue) < 128;
            ::DwmSetWindowAttribute(window_, kImmersiveDarkModeAttribute, &dark,
                                    sizeof(dark));
            app_dark_ = dark;
            app_theme_known_ = true;
          }
          result->Success();
        } else if (method == "systemAccent") {
          const int64_t accent = ReadAccentColor();
          result->Success(accent < 0 ? flutter::EncodableValue()
                                     : flutter::EncodableValue(accent));
        } else if (method == "setLauncherActions") {
          if (const auto* labels = std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto found = labels->find(flutter::EncodableValue("record"));
            if (found != labels->end()) {
              if (const auto* label = std::get_if<std::string>(&found->second)) {
                SetJumpListTasks(Widen(*label));
              }
            }
          }
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
}

void DesktopChannel::ReapplyTitleBarTheme() {
  if (app_theme_known_) {
    ::DwmSetWindowAttribute(window_, kImmersiveDarkModeAttribute, &app_dark_,
                            sizeof(app_dark_));
  }
}

DesktopChannel::~DesktopChannel() {
  if (tray_added_) {
    ::Shell_NotifyIconW(NIM_DELETE, &tray_);
  }
  InhibitSleep(false);
  for (HICON icon : {idle_icon_, recording_icon_, paused_icon_}) {
    if (icon != nullptr) {
      ::DestroyIcon(icon);
    }
  }
}

void DesktopChannel::UpdateTray(const flutter::EncodableMap& arguments) {
  const auto text = [&arguments](const char* key) -> std::string {
    const auto found = arguments.find(flutter::EncodableValue(key));
    if (found == arguments.end()) {
      return std::string();
    }
    const auto* value = std::get_if<std::string>(&found->second);
    return value == nullptr ? std::string() : *value;
  };
  tray_state_ = text("state");
  tray_tooltip_ = Widen(text("tooltip"));
  const auto labels = arguments.find(flutter::EncodableValue("labels"));
  if (labels != arguments.end()) {
    if (const auto* map = std::get_if<flutter::EncodableMap>(&labels->second)) {
      labels_.clear();
      for (const auto& [key, value] : *map) {
        const auto* name = std::get_if<std::string>(&key);
        const auto* label = std::get_if<std::string>(&value);
        if (name != nullptr && label != nullptr) {
          labels_[*name] = Widen(*label);
        }
      }
    }
  }
  if (idle_icon_ == nullptr) {
    idle_icon_ = TrayIcon(false, 0);
    recording_icon_ = TrayIcon(true, RGB(220, 38, 38));
    paused_icon_ = TrayIcon(true, RGB(140, 140, 140));
    taskbar_created_ = ::RegisterWindowMessageW(L"TaskbarCreated");
  }
  tray_.cbSize = sizeof(tray_);
  tray_.hWnd = window_;
  tray_.uID = kTrayId;
  tray_.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE;
  tray_.uCallbackMessage = kTrayMessage;
  tray_.hIcon = tray_state_ == "recording" ? recording_icon_
                : tray_state_ == "paused"  ? paused_icon_
                                           : idle_icon_;
  wcsncpy_s(tray_.szTip, tray_tooltip_.c_str(), _TRUNCATE);
  if (!tray_added_) {
    tray_added_ = AddTrayIcon();
  } else {
    ::Shell_NotifyIconW(NIM_MODIFY, &tray_);
  }
}

bool DesktopChannel::AddTrayIcon() {
  return ::Shell_NotifyIconW(NIM_ADD, &tray_) != FALSE;
}

std::wstring DesktopChannel::Label(const std::string& key) const {
  const auto found = labels_.find(key);
  return found == labels_.end() ? Widen(key) : found->second;
}

void DesktopChannel::ShowTrayMenu() {
  HMENU menu = ::CreatePopupMenu();
  if (menu == nullptr) {
    return;
  }
  ::AppendMenuW(menu, MF_STRING, kMenuShow, Label("open").c_str());
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  if (tray_state_ == "recording") {
    ::AppendMenuW(menu, MF_STRING, kMenuPauseOrResume, Label("pause").c_str());
    ::AppendMenuW(menu, MF_STRING, kMenuStop, Label("stop").c_str());
    ::AppendMenuW(menu, MF_STRING, kMenuMark, Label("mark").c_str());
    ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  } else if (tray_state_ == "paused") {
    ::AppendMenuW(menu, MF_STRING, kMenuPauseOrResume, Label("resume").c_str());
    ::AppendMenuW(menu, MF_STRING, kMenuStop, Label("stop").c_str());
    ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  } else if (tray_state_ == "idle") {
    ::AppendMenuW(menu, MF_STRING, kMenuRecord, Label("record").c_str());
    ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  }
  ::AppendMenuW(menu, MF_STRING, kMenuQuit, Label("quit").c_str());
  ::SetMenuDefaultItem(menu, kMenuShow, FALSE);
  POINT pointer{};
  ::GetCursorPos(&pointer);
  // Without this the menu does not close when the owner clicks elsewhere.
  ::SetForegroundWindow(window_);
  const UINT chosen = ::TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY, pointer.x,
      pointer.y, 0, window_, nullptr);
  ::PostMessageW(window_, WM_NULL, 0, 0);
  ::DestroyMenu(menu);
  switch (chosen) {
    case kMenuShow:
      Raise();
      SendCommand("show");
      break;
    case kMenuRecord:
      Raise();
      SendCommand("record");
      break;
    case kMenuPauseOrResume:
      SendCommand("pauseOrResume");
      break;
    case kMenuStop:
      SendCommand("stop");
      break;
    case kMenuMark:
      SendCommand("mark");
      break;
    case kMenuQuit:
      Raise();
      SendCommand("quit");
      break;
    default:
      break;
  }
}

bool DesktopChannel::HandleTrayMessage(UINT message, WPARAM wparam,
                                       LPARAM lparam) {
  if (taskbar_created_ != 0 && message == taskbar_created_) {
    // Explorer restarted and forgot the icon.
    if (tray_added_) {
      tray_added_ = AddTrayIcon();
    }
    return true;
  }
  if (message != kTrayMessage || wparam != kTrayId) {
    return false;
  }
  switch (LOWORD(lparam)) {
    case WM_LBUTTONUP:
      Raise();
      SendCommand("show");
      break;
    case WM_RBUTTONUP:
    case WM_CONTEXTMENU:
      ShowTrayMenu();
      break;
    default:
      break;
  }
  return true;
}

void DesktopChannel::InhibitSleep(bool inhibit) {
  // The setting belongs to this (the platform) thread and lasts until changed.
  ::SetThreadExecutionState(inhibit ? (ES_CONTINUOUS | ES_SYSTEM_REQUIRED)
                                    : ES_CONTINUOUS);
}

bool DesktopChannel::HandleCopyData(const COPYDATASTRUCT* data) {
  if (data == nullptr || data->dwData != kCopyDataTag) {
    return false;
  }
  std::vector<std::string> arguments;
  if (data->lpData != nullptr && data->cbData > 0) {
    std::istringstream lines(
        std::string(static_cast<const char*>(data->lpData), data->cbData));
    std::string line;
    while (std::getline(lines, line)) {
      arguments.push_back(line);
    }
  }
  Raise();
  AddArguments(arguments);
  return true;
}

void DesktopChannel::AddArguments(const std::vector<std::string>& arguments) {
  for (const std::string& argument : arguments) {
    const std::string command = CommandForArgument(argument);
    if (!command.empty()) {
      SendCommand(command);
    }
  }
}

void DesktopChannel::SendCommand(const std::string& command) {
  if (!dart_ready_) {
    pending_.push_back(command);
    return;
  }
  channel_->InvokeMethod("command",
                         std::make_unique<flutter::EncodableValue>(command));
}

void DesktopChannel::Raise() {
  if (::IsIconic(window_)) {
    ::ShowWindow(window_, SW_RESTORE);
  } else {
    ::ShowWindow(window_, SW_SHOW);
  }
  ::SetForegroundWindow(window_);
}

}  // namespace desktop_integration
