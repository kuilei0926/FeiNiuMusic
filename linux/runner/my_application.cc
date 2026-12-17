#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <pango/pangocairo.h>
#include <unistd.h>

#include <algorithm>
#include <string>
#include <vector>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"
#include "desktop_multi_window/desktop_multi_window_plugin.h"
#include "screen_retriever_linux/screen_retriever_linux_plugin.h"
#include "window_manager/window_manager_plugin.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  FlMethodChannel* system_fonts_channel;
  FlMethodChannel* tray_channel;
  FlMethodChannel* app_exit_channel;
  gboolean app_exit_ready;
  gboolean exiting;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// 所有窗口在 realize 前换成 RGBA visual，桌面歌词窗口才能真正透明。
static void window_added_cb(GtkApplication* application, GtkWindow* window,
                            gpointer) {
  GdkVisual* visual = gdk_screen_get_rgba_visual(gtk_window_get_screen(window));
  if (visual != nullptr) {
    gtk_widget_set_visual(GTK_WIDGET(window), visual);
  }
  // 主窗口之后加入的都是 desktop_multi_window 的窗口（目前只有桌面歌词），
  // 它会在我们的创建回调之前就以带 CSD 阴影的状态 realize 窗口。GTK3 里
  // 带阴影 realize 过的窗口，之后再去边框、改尺寸，阴影边距仍会算进窗口
  // 尺寸（WhiteSur 主题下 760×112 变成 670×22，歌词被裁得看不见），
  // 所以必须在 realize 之前就去掉边框。
  if (g_list_length(gtk_application_get_windows(application)) > 1) {
    gtk_window_set_decorated(window, FALSE);
    // 子窗口的引擎单独销毁会让 Flutter 的任务队列访问已释放的内存；
    // 歌词窗口只由应用自己显示/隐藏，不接受窗口管理器的关闭请求
    // （GNOME「退出」会给每个窗口都发关闭）。
    g_signal_connect(window, "delete-event", G_CALLBACK(gtk_true), nullptr);
  }
}

// 退出时不走 GTK 的逐个销毁窗口/引擎：mpv 线程还会回调已经关闭的 Dart
// isolate，子窗口引擎的销毁也会访问已释放的任务队列，两者都会在退出时崩溃。
// 和 macOS 一样先让 Dart 释放播放器并保存播放状态，然后直接结束进程。
static void prepare_for_exit_cb(GObject* object, GAsyncResult* result,
                                gpointer) {
  g_autoptr(GError) error = nullptr;
  g_autoptr(FlMethodResponse) response = fl_method_channel_invoke_method_finish(
      FL_METHOD_CHANNEL(object), result, &error);
  if (response == nullptr) {
    g_warning("prepareForExit failed: %s", error->message);
  } else if (!FL_IS_METHOD_SUCCESS_RESPONSE(response)) {
    g_warning("prepareForExit did not succeed");
  }
  _exit(0);
}

static gboolean exit_timeout_cb(gpointer) {
  g_warning("prepareForExit timed out");
  _exit(0);
  return G_SOURCE_REMOVE;
}

// 在 window_manager 之后运行：它拦下关闭（隐藏到托盘）时这里不会被调用。
static gboolean main_window_delete_cb(GtkWidget*, GdkEvent*,
                                      gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (self->exiting) return TRUE;
  self->exiting = TRUE;
  for (GList* link = gtk_application_get_windows(GTK_APPLICATION(self));
       link != nullptr; link = link->next) {
    gtk_widget_hide(GTK_WIDGET(link->data));
  }
  if (!self->app_exit_ready) _exit(0);
  fl_method_channel_invoke_method(self->app_exit_channel, "prepareForExit",
                                  nullptr, nullptr, prepare_for_exit_cb,
                                  nullptr);
  g_timeout_add_seconds(5, exit_timeout_cb, nullptr);
  return TRUE;
}

static void app_exit_method_call_cb(FlMethodChannel*, FlMethodCall* call,
                                    gpointer user_data) {
  if (g_strcmp0(fl_method_call_get_name(call), "ready") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  MY_APPLICATION(user_data)->app_exit_ready = TRUE;
  fl_method_call_respond_success(call, nullptr, nullptr);
}

// 桌面歌词窗口的原生通道：window_manager 的 Linux 实现没有
// setIgnoreMouseEvents，show() 也会抢焦点，这里自己实现。
// setInputRegion 的参数是唯一接收鼠标的矩形 [x, y, 宽, 高]，其余部分点击
// 穿透到下层窗口；null 恢复整窗接收。锁定歌词时只留小锁按钮，不用像其他
// 平台那样轮询全局指针（Wayland 读不到全局指针，锁定后会无法解锁）。
static void lyrics_method_call_cb(FlMethodChannel*, FlMethodCall* call,
                                  gpointer user_data) {
  GtkWidget* window = GTK_WIDGET(user_data);
  const gchar* method = fl_method_call_get_name(call);
  if (g_strcmp0(method, "showPassive") == 0) {
    gtk_widget_show(window);
  } else if (g_strcmp0(method, "setInputRegion") == 0) {
    FlValue* args = fl_method_call_get_args(call);
    if (args == nullptr || fl_value_get_type(args) == FL_VALUE_TYPE_NULL) {
      gtk_widget_input_shape_combine_region(window, nullptr);
    } else if (fl_value_get_type(args) == FL_VALUE_TYPE_INT32_LIST &&
               fl_value_get_length(args) == 4) {
      const int32_t* values = fl_value_get_int32_list(args);
      cairo_rectangle_int_t rect = {values[0], values[1], values[2], values[3]};
      cairo_region_t* region = cairo_region_create_rectangle(&rect);
      gtk_widget_input_shape_combine_region(window, region);
      cairo_region_destroy(region);
    } else {
      fl_method_call_respond_error(call, "INVALID_ARGUMENT",
                                   "Expected null or 4 integers", nullptr,
                                   nullptr);
      return;
    }
    // Wayland 下输入区域要等窗口自己的 surface 提交才生效。新版 Flutter 把画面
    // 画在子 surface 上，歌词刷新不会带动窗口提交，必须主动重绘一次，否则
    // 解锁后整窗仍然点不到、拖不动。
    gtk_widget_queue_draw(window);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
}

// 托盘只有在 StatusNotifier 宿主存在时才可见（GNOME 需要 AppIndicator 扩展），
// 没有宿主时 Dart 侧不能把「关闭」变成「隐藏到托盘」，否则窗口再也找不回来。
static void tray_method_call_cb(FlMethodChannel*, FlMethodCall* call,
                                gpointer) {
  if (g_strcmp0(fl_method_call_get_name(call), "hasStatusNotifierHost") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  g_bus_get(
      G_BUS_TYPE_SESSION, nullptr,
      [](GObject*, GAsyncResult* result, gpointer data) {
        g_autoptr(FlMethodCall) pending = FL_METHOD_CALL(data);
        g_autoptr(GError) error = nullptr;
        g_autoptr(GDBusConnection) connection = g_bus_get_finish(result, &error);
        if (connection == nullptr) {
          g_autoptr(FlValue) value = fl_value_new_bool(false);
          fl_method_call_respond_success(pending, value, nullptr);
          return;
        }
        g_dbus_connection_call(
            connection, "org.kde.StatusNotifierWatcher",
            "/StatusNotifierWatcher", "org.freedesktop.DBus.Properties", "Get",
            g_variant_new("(ss)", "org.kde.StatusNotifierWatcher",
                          "IsStatusNotifierHostRegistered"),
            G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, 1000, nullptr,
            [](GObject* object, GAsyncResult* response, gpointer user_data) {
              g_autoptr(FlMethodCall) pending_call = FL_METHOD_CALL(user_data);
              g_autoptr(GError) call_error = nullptr;
              g_autoptr(GVariant) reply = g_dbus_connection_call_finish(
                  G_DBUS_CONNECTION(object), response, &call_error);
              GVariant* property = nullptr;
              if (reply != nullptr) g_variant_get(reply, "(v)", &property);
              bool supported =
                  property != nullptr &&
                  g_variant_is_of_type(property, G_VARIANT_TYPE_BOOLEAN) &&
                  g_variant_get_boolean(property);
              if (property != nullptr) g_variant_unref(property);
              g_autoptr(FlValue) value = fl_value_new_bool(supported);
              fl_method_call_respond_success(pending_call, value, nullptr);
            },
            g_object_ref(pending));
      },
      g_object_ref(call));
}

// desktop_multi_window 新建窗口（目前只有桌面歌词）后的原生设置。
static void lyrics_window_created_cb(FlPluginRegistry* registry) {
  FlView* view = FL_VIEW(registry);
  GtkWindow* window = GTK_WINDOW(gtk_widget_get_toplevel(GTK_WIDGET(view)));
  GdkRGBA transparent = {0, 0, 0, 0};
  fl_view_set_background_color(view, &transparent);
  gtk_widget_set_app_paintable(GTK_WIDGET(window), TRUE);
  // 歌词窗口随播放进度反复显示，不能把键盘焦点从主窗口抢走。
  gtk_window_set_accept_focus(window, FALSE);
  gtk_window_set_focus_on_map(window, FALSE);
  // 只注册歌词窗口用到的插件，不能用 fl_register_plugins：tray_manager 用
  // 全局变量记录菜单点击发给哪个引擎，在这里再注册一遍会让托盘的所有点击
  // 都发到歌词窗口，主窗口收不到（托盘「退出」「显示主窗口」全部失灵）。
  g_autoptr(FlPluginRegistrar) screen_retriever_registrar =
      fl_plugin_registry_get_registrar_for_plugin(registry,
                                                  "ScreenRetrieverLinuxPlugin");
  screen_retriever_linux_plugin_register_with_registrar(
      screen_retriever_registrar);
  g_autoptr(FlPluginRegistrar) window_manager_registrar =
      fl_plugin_registry_get_registrar_for_plugin(registry,
                                                  "WindowManagerPlugin");
  window_manager_plugin_register_with_registrar(window_manager_registrar);

  g_autoptr(FlPluginRegistrar) registrar =
      fl_plugin_registry_get_registrar_for_plugin(registry,
                                                  "DesktopLyricsWindow");
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar),
      "com.feiniu.music/desktop_lyrics_window/native", FL_METHOD_CODEC(codec));
  // 通道挂在窗口上随窗口释放；回调里的窗口指针不额外加引用，避免循环引用。
  fl_method_channel_set_method_call_handler(channel, lyrics_method_call_cb,
                                            window, nullptr);
  g_object_set_data_full(G_OBJECT(window), "feiniu-lyrics-channel", channel,
                         g_object_unref);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

static void system_fonts_method_call_cb(FlMethodChannel*,
                                        FlMethodCall* method_call, gpointer) {
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(fl_method_call_get_name(method_call), "getFamilies") != 0) {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
    fl_method_call_respond(method_call, response, nullptr);
    return;
  }

  PangoFontFamily** native_families = nullptr;
  int family_count = 0;
  pango_font_map_list_families(pango_cairo_font_map_get_default(),
                               &native_families, &family_count);
  std::vector<std::string> families;
  families.reserve(family_count);
  for (int index = 0; index < family_count; ++index) {
    const char* name = pango_font_family_get_name(native_families[index]);
    if (name != nullptr && name[0] != '\0') {
      families.emplace_back(name);
    }
  }
  g_free(native_families);
  std::sort(families.begin(), families.end());
  families.erase(std::unique(families.begin(), families.end()), families.end());

  g_autoptr(FlValue) result = fl_value_new_list();
  for (const auto& family : families) {
    fl_value_append_take(result, fl_value_new_string(family.c_str()));
  }
  response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  fl_method_call_respond(method_call, response, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "feiniumusic");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "feiniumusic");
  }

  gtk_window_set_default_size(window, 1280, 720);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  g_autoptr(FlStandardMethodCodec) system_fonts_codec =
      fl_standard_method_codec_new();
  g_clear_object(&self->system_fonts_channel);
  self->system_fonts_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "com.feiniu.music/system_fonts", FL_METHOD_CODEC(system_fonts_codec));
  fl_method_channel_set_method_call_handler(
      self->system_fonts_channel, system_fonts_method_call_cb, nullptr, nullptr);
  desktop_multi_window_plugin_set_window_created_callback(
      lyrics_window_created_cb);
  g_autoptr(FlStandardMethodCodec) tray_codec = fl_standard_method_codec_new();
  g_clear_object(&self->tray_channel);
  self->tray_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "com.feiniu.music/desktop_tray", FL_METHOD_CODEC(tray_codec));
  fl_method_channel_set_method_call_handler(self->tray_channel,
                                            tray_method_call_cb, nullptr,
                                            nullptr);
  g_autoptr(FlStandardMethodCodec) app_exit_codec =
      fl_standard_method_codec_new();
  g_clear_object(&self->app_exit_channel);
  self->app_exit_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "com.feiniu.music/app_exit", FL_METHOD_CODEC(app_exit_codec));
  fl_method_channel_set_method_call_handler(
      self->app_exit_channel, app_exit_method_call_cb, self, nullptr);
  g_signal_connect_after(window, "delete-event",
                         G_CALLBACK(main_window_delete_cb), self);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
  g_signal_connect(application, "window-added", G_CALLBACK(window_added_cb),
                   nullptr);
  // 便携包没有安装到系统图标主题，窗口图标直接从 bundle 里的资源读取。
  g_autofree gchar* executable = g_file_read_link("/proc/self/exe", nullptr);
  if (executable != nullptr) {
    g_autofree gchar* directory = g_path_get_dirname(executable);
    g_autofree gchar* icon =
        g_build_filename(directory, "data", "flutter_assets", "assets", "icon",
                         "app_icon.png", nullptr);
    g_autoptr(GError) error = nullptr;
    if (!gtk_window_set_default_icon_from_file(icon, &error)) {
      g_warning("Cannot load application icon: %s", error->message);
    }
  }
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->system_fonts_channel);
  g_clear_object(&self->tray_channel);
  g_clear_object(&self->app_exit_channel);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
