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

#include <map>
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
  ~DesktopChannel();

  bool HandleCopyData(const COPYDATASTRUCT* data);

  // Handles the tray icon's messages (#226): clicks on it, and Explorer restarting.
  //
  // Inputs: A message the window received. Outputs: Whether it was the tray's.
  // Side effects: Shows the window or the tray menu, and sends the chosen command to Dart.
  bool HandleTrayMessage(UINT message, WPARAM wparam, LPARAM lparam);

  // Gives the title bar the app's light or dark theme again (#230), after Windows' colour
  // change made the runner apply the system's. Side effects: Sets a DWM window attribute.
  void ReapplyTitleBarTheme();

 private:
  // Shows or updates the tray icon from Dart's `setTray` arguments.
  void UpdateTray(const flutter::EncodableMap& arguments);
  // Adds the icon to the notification area. Outputs: Whether Explorer took it.
  bool AddTrayIcon();
  // Shows the tray menu at the pointer and carries out the chosen item.
  void ShowTrayMenu();
  // The menu label Dart sent for `key`, or `key`.
  std::wstring Label(const std::string& key) const;
  // Keeps the computer awake while `inhibit` (a recording).
  void InhibitSleep(bool inhibit);
  void AddArguments(const std::vector<std::string>& arguments);
  void SendCommand(const std::string& command);
  void Raise();

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  // Commands that came before Dart called `ready`.
  std::vector<std::string> pending_;
  bool dart_ready_ = false;
  // The app's theme, once Dart sent its surface colour (#230).
  bool app_theme_known_ = false;
  BOOL app_dark_ = FALSE;

  // The tray icon (#226).
  NOTIFYICONDATAW tray_{};
  bool tray_added_ = false;
  std::string tray_state_ = "idle";
  std::wstring tray_tooltip_ = L"Koalino";
  std::map<std::string, std::wstring> labels_;
  // The app icon, and with a red (recording) or grey (paused) dot; owned.
  HICON idle_icon_ = nullptr;
  HICON recording_icon_ = nullptr;
  HICON paused_icon_ = nullptr;
  // Explorer's broadcast after it restarts, when the icon must be added again.
  UINT taskbar_created_ = 0;
};

}  // namespace desktop_integration

#endif  // RUNNER_DESKTOP_INTEGRATION_H_
