// Koalino's Linux desktop integration (#223): the window's remembered size and position, its
// minimum size, and the `koalino/desktop` method channel through which Dart minimises, shows and
// recolours the window and receives commands such as `--record` from a second launch.
#ifndef RUNNER_DESKTOP_INTEGRATION_H_
#define RUNNER_DESKTOP_INTEGRATION_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

// The channel's state, owned by the application for the window's lifetime.
typedef struct _DesktopIntegration DesktopIntegration;

// The bundle's icon, `data/koalino.png` next to the executable (#165, #226).
//
// Outputs: The path (free it with g_free), or null when the executable's link cannot be read.
// Side effects: Reads the executable's link.
gchar* desktop_bundle_icon_path();

// Gives `window` its minimum size and the size, position and maximised state saved by the last
// run, or a default sized to the screen and centred.
//
// Inputs: The application window, before it is shown. Outputs: None.
// Side effects: Reads `$XDG_DATA_HOME/<application id>/window-state.ini`; afterwards saves the
// window's state there whenever it is moved, resized, maximised or closed.
void desktop_window_state_attach(GtkWindow* window);

// Opens the `koalino/desktop` channel on `view`'s engine.
//
// Inputs: The application's window and Flutter view, and the command-line arguments of the first
// launch (they may hold `--record`). Outputs: The integration; free it with
// `desktop_integration_free`. Side effects: Registers a method-call handler on the engine.
DesktopIntegration* desktop_integration_new(GtkWindow* window, FlView* view,
                                            gchar** arguments);

// Hands a later launch's arguments to Dart and raises the window.
//
// Inputs: The integration and the second launch's arguments without the program name.
// Outputs: None. Side effects: Presents the window; sends `command` calls (or queues them until
// Dart says it is ready).
void desktop_integration_handle_arguments(DesktopIntegration* self,
                                          gchar** arguments);

// Closes the channel and frees the integration. Side effects: Unregisters the handler.
void desktop_integration_free(DesktopIntegration* self);

// Whether the title bar's light or dark style now follows the app's theme (#230) rather than
// the desktop portal's color-scheme: true once Dart has sent its surface colour.
gboolean desktop_title_bar_follows_app();

#endif  // RUNNER_DESKTOP_INTEGRATION_H_
