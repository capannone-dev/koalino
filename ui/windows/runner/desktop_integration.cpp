// Implements Koalino's Windows desktop integration (#223); see desktop_integration.h.
//
// Single instance: a session-local named mutex. A second launch finds the running window by its
// class and title and sends its arguments, joined by newlines, in a WM_COPYDATA message.
// Window state: the result of GetWindowPlacement, stored as a binary registry value, restored
// only when its rectangle still touches a monitor.
#include "desktop_integration.h"

#include <flutter/standard_method_codec.h>

#include <algorithm>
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
        } else if (method == "setBackgroundColor") {
          // The Flutter view covers the whole client area on Windows: nothing to paint.
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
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
