# FLUTTER_ROOT 只在 flutter/ 子目录的作用域里定义，这里读不到，从生成的配置里取。
if(NOT FLUTTER_ROOT)
  function(fn_p2p_read_flutter_root out)
    include("${CMAKE_SOURCE_DIR}/flutter/ephemeral/generated_config.cmake")
    set(${out} "${FLUTTER_ROOT}" PARENT_SCOPE)
  endfunction()
  fn_p2p_read_flutter_root(FLUTTER_ROOT)
endif()

if(CMAKE_SYSTEM_PROCESSOR MATCHES "^(ARM64|arm64|aarch64|ARMV8|armv8)$" OR CMAKE_GENERATOR_PLATFORM STREQUAL "ARM64")
  set(FN_P2P_ARCH "arm64")
else()
  set(FN_P2P_ARCH "amd64")
endif()
if(WIN32)
  set(FN_P2P_PLATFORM "windows")
  set(FN_P2P_NAME "fn-p2p.exe")
  set(FN_P2P_SUFFIX ".exe")
  set(FN_P2P_DART "${FLUTTER_ROOT}/bin/cache/dart-sdk/bin/dart.exe")
else()
  set(FN_P2P_PLATFORM "linux")
  set(FN_P2P_NAME "fn-p2p")
  set(FN_P2P_SUFFIX "")
  set(FN_P2P_DART "${FLUTTER_ROOT}/bin/cache/dart-sdk/bin/dart")
endif()
set(FN_P2P_OUTPUT "${CMAKE_CURRENT_LIST_DIR}/../fnp2p-${FN_P2P_PLATFORM}-${FN_P2P_ARCH}${FN_P2P_SUFFIX}")

# CI and the Windows packaging script fetch the helper before invoking Flutter.
# Avoid launching a second downloader during CMake configure/build: this can run
# in Flutter's build-hook context where FLUTTER_ROOT/Dart may not be available.
# For local builds, fetch only when the platform helper is missing.
if(NOT EXISTS "${FN_P2P_OUTPUT}")
  execute_process(
    COMMAND "${FN_P2P_DART}" "${CMAKE_CURRENT_LIST_DIR}/../../../tool/fetch_p2p_core.dart"
            --target "${FN_P2P_PLATFORM}" --arch "${FN_P2P_ARCH}"
    WORKING_DIRECTORY "${CMAKE_CURRENT_LIST_DIR}/../../.."
    RESULT_VARIABLE FN_P2P_FETCH_RESULT)
  if(NOT FN_P2P_FETCH_RESULT EQUAL 0)
    message(FATAL_ERROR "Unable to fetch FeiNiuMusicP2PCore release (result: ${FN_P2P_FETCH_RESULT}).")
  endif()
endif()

if(NOT EXISTS "${FN_P2P_OUTPUT}")
  message(FATAL_ERROR "Missing ${FN_P2P_OUTPUT} after fetching the latest P2P release.")
endif()

if(WIN32)
  add_custom_command(TARGET ${BINARY_NAME} POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "${FN_P2P_OUTPUT}" "$<TARGET_FILE_DIR:${BINARY_NAME}>/${FN_P2P_NAME}")
endif()
install(PROGRAMS "${FN_P2P_OUTPUT}" DESTINATION "${CMAKE_INSTALL_PREFIX}" RENAME "${FN_P2P_NAME}" COMPONENT Runtime)
