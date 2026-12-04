// The runner's main window; see flutter_window.h.
#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             std::vector<std::string> arguments)
    : project_(project), arguments_(std::move(arguments)) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  // Last run's size and position, or a centred default (#223), before the view is sized.
  open_maximized_ = desktop_integration::RestorePlacement(GetHandle());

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
  desktop_channel_ = std::make_unique<desktop_integration::DesktopChannel>(
      flutter_controller_->engine()->messenger(), GetHandle(), arguments_);
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (open_maximized_) {
      ::ShowWindow(GetHandle(), SW_SHOWMAXIMIZED);
    } else {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  desktop_integration::SavePlacement(GetHandle());
  desktop_channel_ = nullptr;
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

  // The tray icon's clicks (#226).
  if (desktop_channel_ &&
      desktop_channel_->HandleTrayMessage(message, wparam, lparam)) {
    return 0;
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_GETMINMAXINFO:
      desktop_integration::ApplyMinimumSize(
          hwnd, reinterpret_cast<MINMAXINFO*>(lparam));
      return 0;
    case WM_COPYDATA:
      // A second launch handing over its arguments (#223).
      if (desktop_channel_ &&
          desktop_channel_->HandleCopyData(
              reinterpret_cast<const COPYDATASTRUCT*>(lparam))) {
        return TRUE;
      }
      break;
    case WM_DWMCOLORIZATIONCOLORCHANGED: {
      // The base class applies Windows' light or dark title bar; the app's own theme wins (#230).
      const LRESULT handled =
          Win32Window::MessageHandler(hwnd, message, wparam, lparam);
      if (desktop_channel_) desktop_channel_->ReapplyTitleBarTheme();
      return handled;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
