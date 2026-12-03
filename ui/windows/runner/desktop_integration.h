// Koalino's Windows desktop integration (#223): one running copy per user session, the window's
// minimum size, its size and position between runs, and the `koalino/desktop` method channel
// that lets Dart minimise or raise the window and receive commands such as `--record`.
//
// The Linux runner has the same behaviour in linux/runner/desktop_integration.cc; the Dart side
// is lib/infrastructure/desktop_window_bridge.dart.
#ifndef RUNNER_DESKTOP_INTEGRATION_H_
#define RUNNER_DESKTOP_INTEGRATION_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>
#include <vector>

namespace desktop_integration {

// Claims the single-instance lock for this session, or hands `arguments` to the copy already
// running and asks it to come to the front.
//
// Inputs: The launch's arguments (without the program name).
// Outputs: true when this process is the first and should go on; false when another copy took
// the arguments and this one should exit.
// Side effects: Creates a named mutex that lives as long as the process; may send WM_COPYDATA
// to the running window.
bool ClaimSingleInstance(const std::vector<std::string>& arguments);

// Places a freshly created (still hidden) window: last run's position and size when they are
// still on a monitor, otherwise centred at a comfortable default size.
//
// Inputs: The top-level window. Outputs: Whether it should open maximised.
// Side effects: Moves and resizes the window; reads HKCU\Software\Koalino.
bool RestorePlacement(HWND window);

// Saves the window's restored position, size and maximised state for the next run.
//
// Inputs: The top-level window, before it is destroyed. Outputs: None.
// Side effects: Writes HKCU\Software\Koalino.
void SavePlacement(HWND window);

// Answers WM_GETMINMAXINFO with the minimum window size, scaled for the window's DPI.
//
// Inputs: The window and the message's MINMAXINFO. Outputs: None. Side effects: Fills it.
void ApplyMinimumSize(HWND window, MINMAXINFO* info);

// The `koalino/desktop` channel for one window.
class DesktopChannel {
 public:
  // Creates the channel on `messenger` for `window`; `arguments` are the launch's own, whose
  // commands wait until Dart says it is ready.
  DesktopChannel(flutter::BinaryMessenger* messenger, HWND window,
                 const std::vector<std::string>& arguments);

  // Handles a WM_COPYDATA from a second launch: raises the window and passes its commands on.
  //
  // Inputs: The message's data. Outputs: true when it was Koalino's.
  // Side effects: Shows the window; sends `command` calls to Dart.
  bool HandleCopyData(const COPYDATASTRUCT* data);

 private:
  void AddArguments(const std::vector<std::string>& arguments);
  void SendCommand(const std::string& command);
  void Raise();

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  // Commands that came before Dart called `ready`.
  std::vector<std::string> pending_;
  bool dart_ready_ = false;
};

}  // namespace desktop_integration

#endif  // RUNNER_DESKTOP_INTEGRATION_H_
