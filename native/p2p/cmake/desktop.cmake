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
execute_process(
  COMMAND "${FN_P2P_DART}" "${CMAKE_CURRENT_LIST_DIR}/../../../tool/fetch_p2p_core.dart"
          --target "${FN_P2P_PLATFORM}" --arch "${FN_P2P_ARCH}"
  WORKING_DIRECTORY "${CMAKE_CURRENT_LIST_DIR}/../../.."
  RESULT_VARIABLE FN_P2P_FETCH_RESULT)
if(NOT FN_P2P_FETCH_RESULT EQUAL 0)
  message(FATAL_ERROR "Unable to fetch FeiNiuMusicP2PCore release; no cached helper is available.")
endif()
set(FN_P2P_OUTPUT "${CMAKE_CURRENT_LIST_DIR}/../fnp2p-${FN_P2P_PLATFORM}-${FN_P2P_ARCH}${FN_P2P_SUFFIX}")
if(NOT EXISTS "${FN_P2P_OUTPUT}")
  message(FATAL_ERROR "Missing ${FN_P2P_OUTPUT} after fetching the latest P2P release.")
endif()
add_custom_target(fn_p2p_fetch ALL
  COMMAND "${FN_P2P_DART}" "${CMAKE_CURRENT_LIST_DIR}/../../../tool/fetch_p2p_core.dart"
          --target "${FN_P2P_PLATFORM}" --arch "${FN_P2P_ARCH}"
  WORKING_DIRECTORY "${CMAKE_CURRENT_LIST_DIR}/../../.."
  VERBATIM)
add_dependencies(${BINARY_NAME} fn_p2p_fetch)
if(WIN32)
  add_custom_command(TARGET ${BINARY_NAME} POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "${FN_P2P_OUTPUT}" "$<TARGET_FILE_DIR:${BINARY_NAME}>/${FN_P2P_NAME}")
endif()
install(PROGRAMS "${FN_P2P_OUTPUT}" DESTINATION "${CMAKE_INSTALL_PREFIX}" RENAME "${FN_P2P_NAME}" COMPONENT Runtime)
