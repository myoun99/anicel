#include "os_clipboard.h"

#include <gtk/gtk.h>

#include <cstdint>
#include <cstring>

// UNVERIFIED-ON-DEVICE: authored on the Windows workstation; the Linux
// build is the release workflow's, not every push's.

namespace {

FlMethodChannel* g_clipboard_channel = nullptr;

// GTK numbers no copies, so they are counted as it tells of them.
int64_t g_change = 1;
bool g_has_picture = false;
bool g_has_words = false;

// Whose the clipboard is while what this app put there stands on it.
GObject* g_owner = nullptr;

// The picture this app put there, for as long as it stands on it.
GdkPixbuf* g_put = nullptr;

GtkClipboard* clipboard() {
  return gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
}

FlValue* state() {
  FlValue* said = fl_value_new_map();
  fl_value_set_string_take(said, "change", fl_value_new_int(g_change));
  fl_value_set_string_take(said, "picture", fl_value_new_bool(g_has_picture));
  fl_value_set_string_take(said, "words", fl_value_new_bool(g_has_words));
  return said;
}

void tell() {
  g_autoptr(FlValue) said = state();
  fl_method_channel_invoke_method(g_clipboard_channel, "changed", said,
                                  nullptr, nullptr, nullptr);
}

void on_targets(GtkClipboard* from, GdkAtom* targets, gint count,
                gpointer user_data) {
  g_has_picture = targets != nullptr &&
                  gtk_targets_include_image(targets, count, FALSE);
  g_has_words =
      targets != nullptr && gtk_targets_include_text(targets, count);
  tell();
}

// Counts another program's copy. What this app put there was numbered as it
// was put.
gboolean count_a_copy(gpointer user_data) {
  if (gtk_clipboard_get_owner(clipboard()) != g_owner) {
    g_change += 1;
    gtk_clipboard_request_targets(clipboard(), on_targets, nullptr);
  }
  return G_SOURCE_REMOVE;
}

void on_owner_change(GtkClipboard* from, GdkEvent* event,
                     gpointer user_data) {
  count_a_copy(nullptr);
}

// Answers [call] with a PNG's bytes, or with nothing, and lets go of it.
void answer(FlMethodCall* call, const guchar* png, gsize length) {
  g_autoptr(FlValue) bytes = png == nullptr
                                 ? fl_value_new_null()
                                 : fl_value_new_uint8_list(png, length);
  fl_method_call_respond_success(call, bytes, nullptr);
  g_object_unref(call);
}

void on_picture(GtkClipboard* from, GdkPixbuf* picture, gpointer user_data) {
  FlMethodCall* call = FL_METHOD_CALL(user_data);
  gchar* png = nullptr;
  gsize length = 0;
  if (picture != nullptr) {
    gdk_pixbuf_save_to_buffer(picture, &png, &length, "png", nullptr,
                              nullptr);
  }
  answer(call, reinterpret_cast<const guchar*>(png), length);
  g_free(png);
}

// A PNG as it is: through a pixbuf it would be written again.
void on_png(GtkClipboard* from, GtkSelectionData* data, gpointer user_data) {
  const gint length = gtk_selection_data_get_length(data);
  if (length > 0) {
    answer(FL_METHOD_CALL(user_data), gtk_selection_data_get_data(data),
           static_cast<gsize>(length));
  } else {
    gtk_clipboard_request_image(from, on_picture, user_data);
  }
}

void on_asked(GtkClipboard* from, GtkSelectionData* into, guint info,
              gpointer owner) {
  if (g_put != nullptr) {
    gtk_selection_data_set_pixbuf(into, g_put);
  }
}

// Something took the place of what this app put there. Another program's
// copy may be said here after the change of owner was — with this app its
// owner still, so not counted there — and is counted here too, off this
// call.
void on_taken_over(GtkClipboard* from, gpointer owner) {
  g_clear_object(&g_put);
  g_idle_add(count_a_copy, nullptr);
}

GdkPixbuf* picture_of(FlValue* png) {
  if (fl_value_get_type(png) != FL_VALUE_TYPE_UINT8_LIST) {
    return nullptr;
  }
  g_autoptr(GdkPixbufLoader) loader = gdk_pixbuf_loader_new();
  const gboolean read =
      gdk_pixbuf_loader_write(loader, fl_value_get_uint8_list(png),
                              fl_value_get_length(png), nullptr);
  if (!gdk_pixbuf_loader_close(loader, nullptr) || !read) {
    return nullptr;
  }
  GdkPixbuf* picture = gdk_pixbuf_loader_get_pixbuf(loader);
  return picture == nullptr ? nullptr : GDK_PIXBUF(g_object_ref(picture));
}

bool put(FlValue* png) {
  GdkPixbuf* picture = picture_of(png);
  if (picture == nullptr) {
    return false;
  }
  GtkTargetList* kinds = gtk_target_list_new(nullptr, 0);
  gtk_target_list_add_image_targets(kinds, 0, TRUE);
  gint count = 0;
  GtkTargetEntry* targets = gtk_target_table_new_from_list(kinds, &count);
  // Put over a picture of its own, GTK may clear that one first
  // (on_taken_over) — so this one is kept after.
  const gboolean took = gtk_clipboard_set_with_owner(
      clipboard(), targets, count, on_asked, on_taken_over, g_owner);
  if (took) {
    g_clear_object(&g_put);
    g_put = picture;
    g_change += 1;
    g_has_picture = true;
    g_has_words = false;
    gtk_clipboard_set_can_store(clipboard(), nullptr, 0);
  } else {
    g_object_unref(picture);
  }
  gtk_target_table_free(targets, count);
  gtk_target_list_unref(kinds);
  return took;
}

void on_method_call(FlMethodChannel* channel, FlMethodCall* call,
                    gpointer user_data) {
  const gchar* method = fl_method_call_get_name(call);
  if (strcmp(method, "state") == 0) {
    g_autoptr(FlValue) said = state();
    fl_method_call_respond_success(call, said, nullptr);
  } else if (strcmp(method, "read") == 0) {
    gtk_clipboard_request_contents(clipboard(),
                                   gdk_atom_intern_static_string("image/png"),
                                   on_png, g_object_ref(call));
  } else if (strcmp(method, "put") == 0) {
    g_autoptr(FlValue) said =
        put(fl_method_call_get_args(call)) ? state() : fl_value_new_null();
    fl_method_call_respond_success(call, said, nullptr);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

}  // namespace

void anicel_os_clipboard_register(FlView* view) {
  g_owner = G_OBJECT(view);
  FlBinaryMessenger* messenger =
      fl_engine_get_binary_messenger(fl_view_get_engine(view));
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_clipboard_channel = fl_method_channel_new(messenger, "anicel/os_clipboard",
                                              FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(g_clipboard_channel,
                                            on_method_call, nullptr, nullptr);
  g_signal_connect(clipboard(), "owner-change", G_CALLBACK(on_owner_change),
                   nullptr);
  // What stood there before the app came.
  gtk_clipboard_request_targets(clipboard(), on_targets, nullptr);
}
