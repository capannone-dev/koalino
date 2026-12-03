// The runner's main window: hosts the Flutter view and, through desktop_integration (#223), keeps
// a minimum size, remembers its placement, and answers the `koalino/desktop` channel and second
// launches.
#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>
#include <string>
#include <vector>

#include "desktop_integration.h"

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|; |arguments| are the
  // launch's own, whose commands (such as `--record`) go to Dart once it is ready.
  FlutterWindow(const flutter::DartProject& project,
                std::vector<std::string> arguments);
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

  // The launch's arguments.
  std::vector<std::string> arguments_;

  // The `koalino/desktop` channel, while the Flutter view exists.
  std::unique_ptr<desktop_integration::DesktopChannel> desktop_channel_;

  // Whether the window reopens maximised, as it was when last closed.
  bool open_maximized_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
