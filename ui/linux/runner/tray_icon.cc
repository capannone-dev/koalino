// Implements tray_icon.h (#226). See the header for what the icon offers.

#include "tray_icon.h"

#include <dlfcn.h>
#include <glib/gstdio.h>
#include <unistd.h>

// The part of the app indicator API used, called through the loaded library.
typedef void* (*IndicatorNewFn)(const gchar* id, const gchar* icon_name,
                                gint category);
typedef void (*IndicatorSetStatusFn)(void* indicator, gint status);
typedef void (*IndicatorSetMenuFn)(void* indicator, GtkMenu* menu);
typedef void (*IndicatorSetIconFn)(void* indicator, const gchar* icon_name,
                                   const gchar* description);
typedef void (*IndicatorSetTitleFn)(void* indicator, const gchar* title);

// APP_INDICATOR_CATEGORY_APPLICATION_STATUS and APP_INDICATOR_STATUS_ACTIVE.
static constexpr gint kCategoryApplicationStatus = 0;
static constexpr gint kStatusActive = 1;

struct _TrayIcon {
  gchar* icon_path;            // The app's icon (data/koalino.png).
  gchar* recording_icon_path;  // The icon with a red dot, written on first use.
  gchar* paused_icon_path;     // The icon with a grey dot, written on first use.
  TrayCommandCallback callback;
  gpointer user_data;

  // The app indicator, when its library loaded and a watcher is on the bus.
  void* indicator;
  IndicatorSetStatusFn set_status;
  IndicatorSetMenuFn set_menu;
  IndicatorSetIconFn set_icon;
  IndicatorSetTitleFn set_title;
  IndicatorNewFn indicator_new;

  // Otherwise, GTK's XEmbed status icon.
  GtkStatusIcon* status_icon;
  GtkMenu* menu;

  // What the menu was built for (state and labels), so the tooltip's update every second while
  // recording does not replace a menu the owner has open.
  gchar* menu_key;
};

// The state and labels the menu shows, as one string.
static gchar* menu_key_for(const gchar* state, FlValue* labels) {
  GString* key = g_string_new(state);
  if (labels != nullptr && fl_value_get_type(labels) == FL_VALUE_TYPE_MAP) {
    for (size_t i = 0; i < fl_value_get_length(labels); i++) {
      FlValue* value = fl_value_get_map_value(labels, i);
      if (fl_value_get_type(value) == FL_VALUE_TYPE_STRING) {
        g_string_append_c(key, '\n');
        g_string_append(key, fl_value_get_string(value));
      }
    }
  }
  return g_string_free(key, FALSE);
}

// Whether a StatusNotifierWatcher (the tray host of KDE, XFCE, Cinnamon, and GNOME with the
// AppIndicator extension) is on the session bus.
static gboolean watcher_present() {
  g_autoptr(GDBusConnection) bus =
      g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus == nullptr) return FALSE;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      bus, "org.freedesktop.DBus", "/org/freedesktop/DBus",
      "org.freedesktop.DBus", "NameHasOwner",
      g_variant_new("(s)", "org.kde.StatusNotifierWatcher"),
      G_VARIANT_TYPE("(b)"), G_DBUS_CALL_FLAGS_NONE, 1000, nullptr, nullptr);
  gboolean has_owner = FALSE;
  if (reply != nullptr) g_variant_get(reply, "(b)", &has_owner);
  return has_owner;
}

// Loads the app indicator library, Ayatana's first. Outputs: Whether all symbols were found.
static gboolean load_indicator(TrayIcon* self) {
  const char* libraries[] = {"libayatana-appindicator3.so.1",
                             "libappindicator3.so.1"};
  for (const char* name : libraries) {
    void* library = dlopen(name, RTLD_LAZY | RTLD_LOCAL);
    if (library == nullptr) continue;
    self->indicator_new =
        reinterpret_cast<IndicatorNewFn>(dlsym(library, "app_indicator_new"));
    self->set_status = reinterpret_cast<IndicatorSetStatusFn>(
        dlsym(library, "app_indicator_set_status"));
    self->set_menu = reinterpret_cast<IndicatorSetMenuFn>(
        dlsym(library, "app_indicator_set_menu"));
    self->set_icon = reinterpret_cast<IndicatorSetIconFn>(
        dlsym(library, "app_indicator_set_icon_full"));
    self->set_title = reinterpret_cast<IndicatorSetTitleFn>(
        dlsym(library, "app_indicator_set_title"));
    if (self->indicator_new && self->set_status && self->set_menu &&
        self->set_icon && self->set_title) {
      return TRUE;
    }
    dlclose(library);
  }
  return FALSE;
}

// Writes the app icon with a dot of `red, green, blue` at its lower right to `path`.
// Outputs: Whether it was written. Side effects: Writes a PNG.
static gboolean write_dotted_icon(const gchar* source, const gchar* path,
                                  double red, double green, double blue) {
  g_autoptr(GdkPixbuf) original =
      gdk_pixbuf_new_from_file_at_size(source, 64, 64, nullptr);
  if (original == nullptr) return FALSE;
  const int size = 64;
  cairo_surface_t* surface =
      cairo_image_surface_create(CAIRO_FORMAT_ARGB32, size, size);
  cairo_t* cr = cairo_create(surface);
  gdk_cairo_set_source_pixbuf(cr, original, 0, 0);
  cairo_paint(cr);
  cairo_arc(cr, size * 0.74, size * 0.74, size * 0.24, 0, 2 * G_PI);
  cairo_set_source_rgb(cr, 1, 1, 1);
  cairo_fill_preserve(cr);
  cairo_arc(cr, size * 0.74, size * 0.74, size * 0.19, 0, 2 * G_PI);
  cairo_set_source_rgb(cr, red, green, blue);
  cairo_fill(cr);
  cairo_destroy(cr);
  const gboolean written =
      cairo_surface_write_to_png(surface, path) == CAIRO_STATUS_SUCCESS;
  cairo_surface_destroy(surface);
  return written;
}

// The icon file for `state`; the dotted ones are written to the runtime folder on first use.
static const gchar* icon_for_state(TrayIcon* self, const gchar* state) {
  const gboolean recording = g_strcmp0(state, "recording") == 0;
  const gboolean paused = g_strcmp0(state, "paused") == 0;
  if (!recording && !paused) return self->icon_path;
  gchar** path = recording ? &self->recording_icon_path : &self->paused_icon_path;
  if (*path == nullptr) {
    g_autofree gchar* name = g_strdup_printf(
        "koalino-tray-%s-%d.png", recording ? "recording" : "paused", getpid());
    gchar* candidate = g_build_filename(g_get_user_runtime_dir(), name, nullptr);
    const gboolean written =
        recording ? write_dotted_icon(self->icon_path, candidate, 0.86, 0.15, 0.15)
                  : write_dotted_icon(self->icon_path, candidate, 0.55, 0.55, 0.55);
    if (!written) {
      g_free(candidate);
      return self->icon_path;
    }
    *path = candidate;
  }
  return *path;
}

static void item_activate_cb(GtkMenuItem* item, gpointer user_data) {
  TrayIcon* self = static_cast<TrayIcon*>(user_data);
  const gchar* command =
      static_cast<const gchar*>(g_object_get_data(G_OBJECT(item), "command"));
  if (command != nullptr) self->callback(command, self->user_data);
}

static void add_item(TrayIcon* self, GtkMenu* menu, FlValue* labels,
                     const gchar* label_key, const gchar* command) {
  FlValue* label = labels == nullptr ? nullptr
                                     : fl_value_lookup_string(labels, label_key);
  const gchar* text = label != nullptr && fl_value_get_type(label) == FL_VALUE_TYPE_STRING
                          ? fl_value_get_string(label)
                          : label_key;
  GtkWidget* item = gtk_menu_item_new_with_label(text);
  g_object_set_data_full(G_OBJECT(item), "command", g_strdup(command), g_free);
  g_signal_connect(item, "activate", G_CALLBACK(item_activate_cb), self);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), item);
}

static void add_separator(GtkMenu* menu) {
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());
}

// The menu for `state`.
static GtkMenu* build_menu(TrayIcon* self, const gchar* state, FlValue* labels) {
  GtkMenu* menu = GTK_MENU(gtk_menu_new());
  add_item(self, menu, labels, "open", "show");
  add_separator(menu);
  if (g_strcmp0(state, "recording") == 0) {
    add_item(self, menu, labels, "pause", "pauseOrResume");
    add_item(self, menu, labels, "stop", "stop");
    add_item(self, menu, labels, "mark", "mark");
    add_separator(menu);
  } else if (g_strcmp0(state, "paused") == 0) {
    add_item(self, menu, labels, "resume", "pauseOrResume");
    add_item(self, menu, labels, "stop", "stop");
    add_separator(menu);
  } else if (g_strcmp0(state, "idle") == 0) {
    add_item(self, menu, labels, "record", "record");
    add_separator(menu);
  }
  add_item(self, menu, labels, "quit", "quit");
  gtk_widget_show_all(GTK_WIDGET(menu));
  return menu;
}

G_GNUC_BEGIN_IGNORE_DEPRECATIONS
static void status_icon_activate_cb(GtkStatusIcon* icon, gpointer user_data) {
  TrayIcon* self = static_cast<TrayIcon*>(user_data);
  self->callback("show", self->user_data);
}

static void status_icon_popup_cb(GtkStatusIcon* icon, guint button,
                                 guint activate_time, gpointer user_data) {
  TrayIcon* self = static_cast<TrayIcon*>(user_data);
  if (self->menu != nullptr) {
    gtk_menu_popup(self->menu, nullptr, nullptr, gtk_status_icon_position_menu,
                   icon, button, activate_time);
  }
}
G_GNUC_END_IGNORE_DEPRECATIONS

TrayIcon* tray_icon_new(const gchar* icon_path, TrayCommandCallback callback,
                        gpointer user_data) {
  TrayIcon* self = g_new0(TrayIcon, 1);
  self->icon_path = g_strdup(icon_path);
  self->callback = callback;
  self->user_data = user_data;
  return self;
}

void tray_icon_update(TrayIcon* self, const gchar* state, const gchar* tooltip,
                      FlValue* labels) {
  const gchar* icon = icon_for_state(self, state);
  g_autofree gchar* key = menu_key_for(state, labels);
  const gboolean new_menu = g_strcmp0(key, self->menu_key) != 0;
  GtkMenu* menu = new_menu ? build_menu(self, state, labels) : nullptr;
  if (new_menu) {
    g_free(self->menu_key);
    self->menu_key = g_strdup(key);
  }
  if (self->indicator == nullptr && self->status_icon == nullptr) {
    if (watcher_present() && load_indicator(self)) {
      self->indicator = self->indicator_new(APPLICATION_ID, icon,
                                            kCategoryApplicationStatus);
    }
    if (self->indicator != nullptr) {
      self->set_status(self->indicator, kStatusActive);
    } else {
      G_GNUC_BEGIN_IGNORE_DEPRECATIONS
      self->status_icon = gtk_status_icon_new_from_file(icon);
      gtk_status_icon_set_title(self->status_icon, "Koalino");
      G_GNUC_END_IGNORE_DEPRECATIONS
      g_signal_connect(self->status_icon, "activate",
                       G_CALLBACK(status_icon_activate_cb), self);
      g_signal_connect(self->status_icon, "popup-menu",
                       G_CALLBACK(status_icon_popup_cb), self);
    }
  }
  if (self->indicator != nullptr) {
    self->set_icon(self->indicator, icon, tooltip);
    self->set_title(self->indicator, tooltip);
    if (menu != nullptr) {
      // The indicator keeps its own reference to the menu.
      self->set_menu(self->indicator, menu);
      if (self->menu != nullptr) g_object_unref(self->menu);
      self->menu = GTK_MENU(g_object_ref_sink(menu));
    }
  } else {
    G_GNUC_BEGIN_IGNORE_DEPRECATIONS
    gtk_status_icon_set_from_file(self->status_icon, icon);
    gtk_status_icon_set_tooltip_text(self->status_icon, tooltip);
    G_GNUC_END_IGNORE_DEPRECATIONS
    if (menu != nullptr) {
      if (self->menu != nullptr) {
        gtk_widget_destroy(GTK_WIDGET(self->menu));
        g_object_unref(self->menu);
      }
      self->menu = GTK_MENU(g_object_ref_sink(menu));
    }
  }
}

gboolean tray_icon_has_host(TrayIcon* self) {
  if (watcher_present()) return TRUE;
  G_GNUC_BEGIN_IGNORE_DEPRECATIONS
  return self->status_icon != nullptr &&
         gtk_status_icon_is_embedded(self->status_icon);
  G_GNUC_END_IGNORE_DEPRECATIONS
}

void tray_icon_free(TrayIcon* self) {
  if (self == nullptr) return;
  g_clear_object(&self->status_icon);
  if (self->menu != nullptr) {
    gtk_widget_destroy(GTK_WIDGET(self->menu));
    g_object_unref(self->menu);
  }
  gchar* written[] = {self->recording_icon_path, self->paused_icon_path};
  for (gchar* path : written) {
    if (path != nullptr) {
      g_unlink(path);
      g_free(path);
    }
  }
  g_free(self->menu_key);
  g_free(self->icon_path);
  g_free(self);
}
