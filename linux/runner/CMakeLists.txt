cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

# Flutter 3.50 的 libflutter_linux_gtk.so 对外暴露了一部分 _Unwind_* 函数（缺
# _Unwind_GetCFA 等）。mpv 用 LuaJIT 跑内置脚本时会一半解析到引擎、一半解析到
# libgcc_s，两套上下文结构不同，启动时约一半概率崩溃（Arch 等用 LuaJIT 编译
# mpv 的发行版）。让 libgcc_s 排在依赖的最前面，统一使用系统的实现。
target_link_options(${BINARY_NAME} BEFORE PRIVATE
  "LINKER:--push-state,--no-as-needed" "-lgcc_s" "LINKER:--pop-state")

# Add dependency libraries. Add any application-specific dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK)

target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")
