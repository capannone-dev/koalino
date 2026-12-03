// Koalino's icon in the desktop's tray (#226): idle, it offers Open Koalino, New recording and
// Quit; while recording, a red dot on the icon and Pause or Resume, Stop recording and Mark this
// moment. It uses the StatusNotifierItem protocol through libayatana-appindicator3 (or
// libappindicator3), loaded at run time so Koalino starts without it, and falls back to GTK's
// XEmbed status icon (XFCE, MATE and other X11 panels). GNOME shows neither without the
// AppIndicator extension; `tray_icon_has_host` lets the app suggest it.

#ifndef RUNNER_TRAY_ICON_H_
#define RUNNER_TRAY_ICON_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

G_BEGIN_DECLS

// Called with the command of a chosen menu item: "show", "record", "pauseOrResume", "stop",
// "mark" or "quit".
typedef void (*TrayCommandCallback)(const gchar* command, gpointer user_data);

typedef struct _TrayIcon TrayIcon;

// Creates the tray icon, not yet shown.
//
// Inputs: The bundle's icon file (`data/koalino.png`), the callback and its data.
// Outputs: The tray icon; free it with `tray_icon_free`. Side effects: Loads the app indicator
// library if present.
TrayIcon* tray_icon_new(const gchar* icon_path, TrayCommandCallback callback,
                        gpointer user_data);

// Shows the icon in `state` ("idle", "recording", "paused" or "stopping"), with `tooltip` and
// the menu's translated `labels` (a map with open, record, pause, resume, stop, mark and quit).
//
// Side effects: Shows or updates the icon and rebuilds its menu; writes the recording icons to
// the user's runtime folder once.
void tray_icon_update(TrayIcon* self, const gchar* state, const gchar* tooltip,
                      FlValue* labels);

// Whether the desktop shows tray icons: a StatusNotifierWatcher is on the session bus, or the
// XEmbed icon was embedded in a panel.
//
// Side effects: Asks the session bus once per call.
gboolean tray_icon_has_host(TrayIcon* self);

// Removes the icon and frees it. Side effects: Unloads nothing (the library stays loaded).
void tray_icon_free(TrayIcon* self);

G_END_DECLS

#endif  // RUNNER_TRAY_ICON_H_
