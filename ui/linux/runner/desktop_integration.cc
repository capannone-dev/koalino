// Koalino's Linux desktop integration (#223). See desktop_integration.h for the contract and
// ui/linux/README.md for how it fits the runner.
#include "desktop_integration.h"

#include "tray_icon.h"

#include <cstring>
#include <gio/gunixfdlist.h>
#include <unistd.h>

// The smallest window the desktop layout fits (a compact rail, the meeting list and a detail).
static constexpr gint kMinimumWidth = 720;
static constexpr gint kMinimumHeight = 520;
// The first window: at most this size, and at most 90% of the screen's work area.
static constexpr gint kDefaultWidth = 1280;
static constexpr gint kDefaultHeight = 820;
// How long after the last move or resize the state is written, so a drag writes once.
static constexpr guint kSaveDelayMs = 500;

static constexpr char kChannelName[] = "koalino/desktop";
static constexpr char kStateGroup[] = "window";

// ----------------------------------------------------------------------------------------------
// Window state
// ----------------------------------------------------------------------------------------------

// What is remembered about one window, plus the pending write.
typedef struct {
  GtkWindow* window;
  // The size and position while neither maximised nor fullscreen.
  gint x, y, width, height;
  gboolean has_position;
  gboolean maximized;
  // The pending delayed write, or 0.
  guint save_source;
} WindowState;

// The state file: `$XDG_DATA_HOME/<application id>/window-state.ini`, the folder the app's
// support directory already uses. The caller frees the path.
static gchar* window_state_path() {
  return g_build_filename(g_get_user_data_dir(), APPLICATION_ID,
                          "window-state.ini", nullptr);
}

// Whether positions mean anything: X11 lets applications place windows; Wayland does not.
static gboolean display_places_windows() {
  GdkDisplay* display = gdk_display_get_default();
  return display != nullptr &&
         g_strcmp0(G_OBJECT_TYPE_NAME(display), "GdkX11Display") == 0;
}

// The work area of the monitor holding (x, y), or of the primary monitor when `point` is false.
//
// Outputs: Whether a monitor was found; `area` receives its work area.
static gboolean monitor_work_area(gboolean point, gint x, gint y,
                                  GdkRectangle* area) {
  GdkDisplay* display = gdk_display_get_default();
  if (display == nullptr) return FALSE;
  GdkMonitor* monitor = point ? gdk_display_get_monitor_at_point(display, x, y)
                              : gdk_display_get_primary_monitor(display);
  if (monitor == nullptr && gdk_display_get_n_monitors(display) > 0) {
    monitor = gdk_display_get_monitor(display, 0);
  }
  if (monitor == nullptr) return FALSE;
  gdk_monitor_get_workarea(monitor, area);
  return area->width > 0 && area->height > 0;
}

// Writes the remembered state now.
//
// Side effects: Creates the data folder if needed and replaces the state file atomically.
static void window_state_write(WindowState* state) {
  g_autoptr(GKeyFile) file = g_key_file_new();
  g_key_file_set_integer(file, kStateGroup, "width", state->width);
  g_key_file_set_integer(file, kStateGroup, "height", state->height);
  g_key_file_set_boolean(file, kStateGroup, "maximized", state->maximized);
  if (state->has_position) {
    g_key_file_set_integer(file, kStateGroup, "x", state->x);
    g_key_file_set_integer(file, kStateGroup, "y", state->y);
  }
  g_autofree gchar* path = window_state_path();
  g_autofree gchar* folder = g_path_get_dirname(path);
  g_mkdir_with_parents(folder, 0700);
  g_autoptr(GError) error = nullptr;
  if (!g_key_file_save_to_file(file, path, &error)) {
    g_debug("The window's size could not be saved: %s", error->message);
  }
}

// The delayed write after moves and resizes.
static gboolean window_state_save_cb(gpointer user_data) {
  WindowState* state = static_cast<WindowState*>(user_data);
  state->save_source = 0;
  window_state_write(state);
  return G_SOURCE_REMOVE;
}

// Schedules a write, replacing one already pending.
static void window_state_schedule(WindowState* state) {
  if (state->save_source != 0) g_source_remove(state->save_source);
  state->save_source =
      g_timeout_add(kSaveDelayMs, window_state_save_cb, state);
}

// Notes a move or resize of the window while it is in its normal state.
static gboolean window_configure_cb(GtkWidget* widget, GdkEventConfigure* event,
                                    gpointer user_data) {
  WindowState* state = static_cast<WindowState*>(user_data);
  if (!state->maximized) {
    gtk_window_get_size(state->window, &state->width, &state->height);
    if (display_places_windows()) {
      gtk_window_get_position(state->window, &state->x, &state->y);
      state->has_position = TRUE;
    }
    window_state_schedule(state);
  }
  return FALSE;
}

// Notes the window being maximised or restored.
static gboolean window_state_event_cb(GtkWidget* widget,
                                      GdkEventWindowState* event,
                                      gpointer user_data) {
  WindowState* state = static_cast<WindowState*>(user_data);
  const gboolean maximized =
      (event->new_window_state & GDK_WINDOW_STATE_MAXIMIZED) != 0;
  if (maximized != state->maximized) {
    state->maximized = maximized;
    window_state_schedule(state);
  }
  return FALSE;
}

// Writes a pending state before the window goes, and frees the tracker.
static void window_destroy_cb(GtkWidget* widget, gpointer user_data) {
  WindowState* state = static_cast<WindowState*>(user_data);
  if (state->save_source != 0) {
    g_source_remove(state->save_source);
    state->save_source = 0;
    window_state_write(state);
  }
  g_free(state);
}

void desktop_window_state_attach(GtkWindow* window) {
  GdkGeometry geometry = {};
  geometry.min_width = kMinimumWidth;
  geometry.min_height = kMinimumHeight;
  gtk_window_set_geometry_hints(window, nullptr, &geometry, GDK_HINT_MIN_SIZE);

  WindowState* state = g_new0(WindowState, 1);
  state->window = window;

  g_autoptr(GKeyFile) file = g_key_file_new();
  g_autofree gchar* path = window_state_path();
  const gboolean saved =
      g_key_file_load_from_file(file, path, G_KEY_FILE_NONE, nullptr) &&
      g_key_file_has_key(file, kStateGroup, "width", nullptr);

  GdkRectangle area = {0, 0, 0, 0};
  if (saved) {
    state->width = g_key_file_get_integer(file, kStateGroup, "width", nullptr);
    state->height = g_key_file_get_integer(file, kStateGroup, "height", nullptr);
    state->maximized =
        g_key_file_get_boolean(file, kStateGroup, "maximized", nullptr);
    state->has_position =
        g_key_file_has_key(file, kStateGroup, "x", nullptr) &&
        g_key_file_has_key(file, kStateGroup, "y", nullptr);
    state->x = g_key_file_get_integer(file, kStateGroup, "x", nullptr);
    state->y = g_key_file_get_integer(file, kStateGroup, "y", nullptr);
  }
  // A window saved on a monitor that is gone, or larger than this screen, is brought back.
  const gboolean on_screen =
      state->has_position && display_places_windows() &&
      monitor_work_area(TRUE, state->x + state->width / 2,
                        state->y + state->height / 2, &area) &&
      state->x + state->width / 2 >= area.x &&
      state->x + state->width / 2 < area.x + area.width &&
      state->y + state->height / 2 >= area.y &&
      state->y + state->height / 2 < area.y + area.height;
  if (!on_screen) {
    state->has_position = FALSE;
    if (!monitor_work_area(FALSE, 0, 0, &area)) {
      area.width = kDefaultWidth;
      area.height = kDefaultHeight;
    }
  }
  if (!saved || state->width <= 0 || state->height <= 0) {
    state->width = MIN(kDefaultWidth, area.width * 9 / 10);
    state->height = MIN(kDefaultHeight, area.height * 9 / 10);
  }
  state->width = CLAMP(state->width, kMinimumWidth, MAX(area.width, kMinimumWidth));
  state->height =
      CLAMP(state->height, kMinimumHeight, MAX(area.height, kMinimumHeight));

  gtk_window_set_default_size(window, state->width, state->height);
  if (state->has_position) {
    gtk_window_move(window, state->x, state->y);
  } else {
    gtk_window_set_position(window, GTK_WIN_POS_CENTER);
  }
  if (state->maximized) gtk_window_maximize(window);

  g_signal_connect(window, "configure-event", G_CALLBACK(window_configure_cb),
                   state);
  g_signal_connect(window, "window-state-event",
                   G_CALLBACK(window_state_event_cb), state);
  g_signal_connect(window, "destroy", G_CALLBACK(window_destroy_cb), state);
}

// ----------------------------------------------------------------------------------------------
// The koalino/desktop channel
// ----------------------------------------------------------------------------------------------


// The bundle's icon, `data/koalino.png` next to the executable (#165, #226).
//
// Outputs: The path (free it), or null when the executable's link cannot be read.
// Side effects: Reads the executable's link.
gchar* desktop_bundle_icon_path() {
  g_autofree gchar* executable = g_file_read_link("/proc/self/exe", nullptr);
  if (executable == nullptr) return nullptr;
  g_autofree gchar* bundle = g_path_get_dirname(executable);
  return g_build_filename(bundle, "data", "koalino.png", nullptr);
}

struct _DesktopIntegration {
  GtkWindow* window;
  // The tray icon (#226), created on Dart's first `setTray`.
  TrayIcon* tray;
  // The cookie of the desktop's sleep and idle inhibition while recording (#226), or 0.
  guint inhibit_cookie;
  // The file descriptor holding logind's sleep inhibition while recording (#226), or -1.
  gint logind_inhibit_fd;
  FlView* view;
  FlMethodChannel* channel;
  // Commands that came before Dart was listening; sent as the answer to `ready`.
  GPtrArray* pending_commands;
  gboolean dart_ready;
};

// The command a launch argument asks for, or null for arguments Koalino does not know.
static const gchar* command_for_argument(const gchar* argument) {
  if (g_strcmp0(argument, "--record") == 0) return "record";
  return nullptr;
}

// Sends `command` to Dart, or keeps it until Dart is ready.
static void send_command(DesktopIntegration* self, const gchar* command) {
  if (!self->dart_ready) {
    g_ptr_array_add(self->pending_commands, g_strdup(command));
    return;
  }
  g_autoptr(FlValue) arguments = fl_value_new_string(command);
  fl_method_channel_invoke_method(self->channel, "command", arguments, nullptr,
                                  nullptr, nullptr);
}

// Queues the commands found in `arguments`.
static void take_arguments(DesktopIntegration* self, gchar** arguments) {
  for (gchar** argument = arguments; argument != nullptr && *argument != nullptr;
       argument++) {
    if (const gchar* command = command_for_argument(*argument)) {
      send_command(self, command);
    }
  }
}

// Answers Dart's calls. Unknown methods answer "not implemented", so a newer Dart side can
// check for features an older runner lacks.
// Asks logind to block sleep while recording (#226), as `systemd-inhibit` does: it works on any
// desktop with systemd, where GTK's inhibition only reaches GNOME's session manager.
//
// Outputs: The file descriptor holding the inhibition (close it to release), or -1.
// Side effects: Calls logind on the system bus.
static gint logind_inhibit_sleep() {
  g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, nullptr, nullptr);
  if (bus == nullptr) return -1;
  GUnixFDList* fds = nullptr;
  g_autoptr(GVariant) reply = g_dbus_connection_call_with_unix_fd_list_sync(
      bus, "org.freedesktop.login1", "/org/freedesktop/login1",
      "org.freedesktop.login1.Manager", "Inhibit",
      g_variant_new("(ssss)", "sleep", "Koalino", "Recording a meeting", "block"),
      G_VARIANT_TYPE("(h)"), G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, &fds, nullptr,
      nullptr);
  gint fd = -1;
  if (reply != nullptr && fds != nullptr) {
    gint32 index = 0;
    g_variant_get(reply, "(h)", &index);
    fd = g_unix_fd_list_get(fds, index, nullptr);
  }
  g_clear_object(&fds);
  return fd;
}

// Carries out a tray menu item (#226): Open and New recording show the window first.
static void tray_command_cb(const gchar* command, gpointer user_data) {
  DesktopIntegration* self = static_cast<DesktopIntegration*>(user_data);
  if (g_strcmp0(command, "show") == 0 || g_strcmp0(command, "record") == 0) {
    gtk_widget_show(GTK_WIDGET(self->window));
    gtk_window_deiconify(self->window);
    gtk_window_present(self->window);
  }
  send_command(self, command);
}

// Reads the desktop's accent colour from the XDG portal (#228): `org.freedesktop.appearance
// accent-color`, an (ddd) sRGB triple in 0..1 that GNOME 47+ and KDE publish. A value out of
// range means the desktop has none.
//
// Outputs: The colour as 0xAARRGGBB, or a negative number when there is none (no portal, an
// older portal, XFCE). Side effects: One D-Bus call on the session bus, waiting at most 500 ms.
static gint64 portal_accent_color() {
  g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus == nullptr) return -1;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      bus, "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
      "org.freedesktop.portal.Settings", "ReadOne",
      g_variant_new("(ss)", "org.freedesktop.appearance", "accent-color"),
      G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, 500, nullptr, nullptr);
  if (reply == nullptr) return -1;
  g_autoptr(GVariant) value = nullptr;
  g_variant_get(reply, "(v)", &value);
  while (value != nullptr && g_variant_is_of_type(value, G_VARIANT_TYPE_VARIANT)) {
    GVariant* inner = g_variant_get_variant(value);
    g_variant_unref(value);
    value = inner;
  }
  if (value == nullptr || !g_variant_is_of_type(value, G_VARIANT_TYPE("(ddd)"))) return -1;
  gdouble red = 0, green = 0, blue = 0;
  g_variant_get(value, "(ddd)", &red, &green, &blue);
  const gdouble channels[] = {red, green, blue};
  for (gdouble channel_value : channels) {
    if (channel_value < 0 || channel_value > 1) return -1;
  }
  const auto byte = [](gdouble channel_value) {
    return static_cast<gint64>(channel_value * 255 + 0.5);
  };
  return (static_cast<gint64>(0xff) << 24) | (byte(red) << 16) | (byte(green) << 8) | byte(blue);
}

// Set once Dart has sent its surface colour: from then on the title bar's light or dark style
// follows the app's theme, not the desktop portal's (#230).
static gboolean title_bar_follows_app = FALSE;

gboolean desktop_title_bar_follows_app() { return title_bar_follows_app; }

static void method_call_cb(FlMethodChannel* channel, FlMethodCall* method_call,
                           gpointer user_data) {
  DesktopIntegration* self = static_cast<DesktopIntegration*>(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);
  g_autoptr(FlMethodResponse) response = nullptr;

  if (strcmp(method, "ready") == 0) {
    g_autoptr(FlValue) commands = fl_value_new_list();
    for (guint i = 0; i < self->pending_commands->len; i++) {
      fl_value_append_take(commands,
                           fl_value_new_string(static_cast<const gchar*>(
                               g_ptr_array_index(self->pending_commands, i))));
    }
    g_ptr_array_set_size(self->pending_commands, 0);
    self->dart_ready = TRUE;
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(commands));
  } else if (strcmp(method, "setTray") == 0 && args != nullptr &&
             fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
    FlValue* state = fl_value_lookup_string(args, "state");
    FlValue* tooltip = fl_value_lookup_string(args, "tooltip");
    if (self->tray == nullptr) {
      g_autofree gchar* icon = desktop_bundle_icon_path();
      self->tray = tray_icon_new(icon, tray_command_cb, self);
    }
    tray_icon_update(
        self->tray,
        state != nullptr && fl_value_get_type(state) == FL_VALUE_TYPE_STRING
            ? fl_value_get_string(state)
            : "idle",
        tooltip != nullptr && fl_value_get_type(tooltip) == FL_VALUE_TYPE_STRING
            ? fl_value_get_string(tooltip)
            : "Koalino",
        fl_value_lookup_string(args, "labels"));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "trayHost") == 0) {
    g_autoptr(FlValue) shown = fl_value_new_bool(
        self->tray != nullptr && tray_icon_has_host(self->tray));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(shown));
  } else if (strcmp(method, "inhibitSleep") == 0 && args != nullptr &&
             fl_value_get_type(args) == FL_VALUE_TYPE_BOOL) {
    GtkApplication* application = gtk_window_get_application(self->window);
    if (fl_value_get_bool(args) && self->inhibit_cookie == 0 &&
        application != nullptr) {
      // GTK asks the session (the portal, GNOME's or the freedesktop manager) to keep the
      // computer from sleeping or idling while a meeting is recorded.
      self->inhibit_cookie = gtk_application_inhibit(
          application, self->window,
          static_cast<GtkApplicationInhibitFlags>(GTK_APPLICATION_INHIBIT_SUSPEND |
                                                  GTK_APPLICATION_INHIBIT_IDLE),
          "Recording a meeting");
      if (self->logind_inhibit_fd < 0) self->logind_inhibit_fd = logind_inhibit_sleep();
    } else if (!fl_value_get_bool(args) && self->inhibit_cookie != 0 &&
               application != nullptr) {
      gtk_application_uninhibit(application, self->inhibit_cookie);
      self->inhibit_cookie = 0;
    }
    if (!fl_value_get_bool(args) && self->logind_inhibit_fd >= 0) {
      close(self->logind_inhibit_fd);
      self->logind_inhibit_fd = -1;
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "systemAccent") == 0) {
    const gint64 accent = portal_accent_color();
    g_autoptr(FlValue) value = accent < 0 ? fl_value_new_null() : fl_value_new_int(accent);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(value));
  } else if (strcmp(method, "setLauncherActions") == 0) {
    // Linux lists New recording in the installed desktop entry, translated there.
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "minimize") == 0) {
    gtk_window_iconify(self->window);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "show") == 0) {
    gtk_widget_show(GTK_WIDGET(self->window));
    gtk_window_deiconify(self->window);
    gtk_window_present(self->window);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "setBackgroundColor") == 0 && args != nullptr &&
             fl_value_get_type(args) == FL_VALUE_TYPE_INT) {
    const guint32 argb = static_cast<guint32>(fl_value_get_int(args));
    GdkRGBA color = {((argb >> 16) & 0xff) / 255.0, ((argb >> 8) & 0xff) / 255.0,
                     (argb & 0xff) / 255.0, ((argb >> 24) & 0xff) / 255.0};
    fl_view_set_background_color(self->view, &color);
    // The title bar follows the app's own light or dark theme (#230), which the owner may set
    // apart from the desktop's: a dark surface asks GTK for its dark variant.
    const gdouble luminance = 0.2126 * color.red + 0.7152 * color.green + 0.0722 * color.blue;
    title_bar_follows_app = TRUE;
    GtkSettings* settings = gtk_settings_get_default();
    if (settings != nullptr) {
      g_object_set(settings, "gtk-application-prefer-dark-theme", luminance < 0.5, nullptr);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond(method_call, response, &error)) {
    g_warning("Failed to answer %s: %s", method, error->message);
  }
}

DesktopIntegration* desktop_integration_new(GtkWindow* window, FlView* view,
                                            gchar** arguments) {
  DesktopIntegration* self = g_new0(DesktopIntegration, 1);
  self->window = window;
  self->view = view;
  self->pending_commands = g_ptr_array_new_with_free_func(g_free);
  self->logind_inhibit_fd = -1;
  FlEngine* engine = fl_view_get_engine(view);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->channel = fl_method_channel_new(fl_engine_get_binary_messenger(engine),
                                        kChannelName, FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->channel, method_call_cb, self,
                                            nullptr);
  take_arguments(self, arguments);
  return self;
}

void desktop_integration_handle_arguments(DesktopIntegration* self,
                                          gchar** arguments) {
  gtk_window_present(self->window);
  take_arguments(self, arguments);
}

void desktop_integration_free(DesktopIntegration* self) {
  if (self == nullptr) return;
  fl_method_channel_set_method_call_handler(self->channel, nullptr, nullptr,
                                            nullptr);
  tray_icon_free(self->tray);
  if (self->logind_inhibit_fd >= 0) close(self->logind_inhibit_fd);
  g_clear_object(&self->channel);
  g_ptr_array_unref(self->pending_commands);
  g_free(self);
}
