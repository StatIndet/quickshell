find_package(Qt6 REQUIRED COMPONENTS Test)
find_program(BASH_EXECUTABLE bash REQUIRED)

qt_add_executable(icon_theme_controller_tests
    icon_theme_controller_test.cpp
)
target_include_directories(icon_theme_controller_tests PRIVATE
    ${CLAVIS_SOURCE_ROOT}/core/plugin/runtime/src
)
target_link_libraries(icon_theme_controller_tests PRIVATE
    ClavisRuntime Qt6::Gui Qt6::Qml Qt6::Test
)
add_test(NAME icon_theme_controller_tests COMMAND icon_theme_controller_tests)
set_tests_properties(icon_theme_controller_tests PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QPA_PLATFORMTHEME="
)

# These are black-box checks for the shell-owned configuration writers.  They
# exercise their generated output and validation behavior; source layout is
# intentionally not part of the CTest suite.
add_test(
    NAME niri_cursor_config_tests
    COMMAND ${BASH_EXECUTABLE}
        ${CLAVIS_SOURCE_ROOT}/tests/test_niri_cursor_config.sh
)

add_test(
    NAME manage_niri_effects_tests
    COMMAND ${BASH_EXECUTABLE}
        ${CLAVIS_SOURCE_ROOT}/tests/test_manage_niri_effects.sh
)

add_test(
    NAME matugen_registry_tests
    COMMAND ${BASH_EXECUTABLE}
        ${CLAVIS_SOURCE_ROOT}/tests/test_matugen_registry.sh
)
set_tests_properties(matugen_registry_tests PROPERTIES SKIP_RETURN_CODE 77)

add_test(
    NAME qml_unit_tests
    COMMAND Qt6::qmltestrunner -input ${CLAVIS_SOURCE_ROOT}/tests/qml
)
set_tests_properties(qml_unit_tests PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QPA_PLATFORMTHEME=;QML_IMPORT_PATH=${CLAVIS_QML_BUILD_DIR}"
)

qt_add_executable(niri_workspace_deriver_tests
    niri_workspace_deriver_test.cpp
)

target_link_libraries(niri_workspace_deriver_tests PRIVATE
    ClavisNiriCore
    Qt6::Core
    Qt6::Test
)

add_test(NAME niri_workspace_deriver_tests COMMAND niri_workspace_deriver_tests)

qt_add_executable(audio_visual_analyzer_tests
    audio_visual_analyzer_test.cpp
)

target_link_libraries(audio_visual_analyzer_tests PRIVATE
    ClavisCavaCore
    Qt6::Core
    Qt6::Test
)

add_test(NAME audio_visual_analyzer_tests COMMAND audio_visual_analyzer_tests)

qt_add_executable(lyrics_tests
    lyrics_test.cpp
)

target_link_libraries(lyrics_tests PRIVATE
    ClavisLyrics
    Qt6::Core
    Qt6::Network
    Qt6::Qml
    Qt6::Test
)

target_include_directories(lyrics_tests PRIVATE
    ${CLAVIS_SOURCE_ROOT}/core/plugin/lyrics/src
)

add_test(NAME lyrics_tests COMMAND lyrics_tests)

qt_add_executable(clavis_paths_tests
    clavis_paths_test.cpp
)

target_link_libraries(clavis_paths_tests PRIVATE
    ClavisRuntimeCore
    Qt6::Core
    Qt6::Test
)

add_test(NAME clavis_paths_tests COMMAND clavis_paths_tests)

qt_add_executable(wallpaper_analyzer_tests
    wallpaper_analyzer_test.cpp
)

target_link_libraries(wallpaper_analyzer_tests PRIVATE
    ClavisDesktopCardsCore
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Test
)

target_include_directories(wallpaper_analyzer_tests PRIVATE
    ${CLAVIS_SOURCE_ROOT}/core/plugin/desktopcards/src
)

add_test(NAME wallpaper_analyzer_tests COMMAND wallpaper_analyzer_tests)

qt_add_executable(weather_climate_normals_tests
    weather_climate_normals_test.cpp
)

target_link_libraries(weather_climate_normals_tests PRIVATE
    ClavisWeatherCore
    Qt6::Core
    Qt6::Network
    Qt6::Test
)

target_include_directories(weather_climate_normals_tests PRIVATE
    ${CLAVIS_SOURCE_ROOT}/core/src
)

add_test(NAME weather_climate_normals_tests COMMAND weather_climate_normals_tests)

qt_add_executable(i18n_manager_tests
    i18n_manager_test.cpp
)
target_link_libraries(i18n_manager_tests PRIVATE
    ClavisI18n
    Qt6::Core
    Qt6::Test
)
add_test(NAME i18n_manager_tests COMMAND i18n_manager_tests)

find_package(Python3 REQUIRED COMPONENTS Interpreter)
add_test(NAME niri_config_contracts COMMAND ${Python3_EXECUTABLE} ${CLAVIS_SOURCE_ROOT}/tests/test_niri_config.py)

qt_add_executable(device_state_tests device_state_test.cpp)
target_link_libraries(device_state_tests PRIVATE ClavisRuntimeCore Qt6::Core Qt6::Test)
add_test(NAME device_state_tests COMMAND device_state_tests)

qt_add_executable(gamma_curve_tests gamma_curve_test.cpp
    ../plugin/gamma/src/gamma_curve.cpp)
target_include_directories(gamma_curve_tests PRIVATE ../plugin/gamma/src)
target_link_libraries(gamma_curve_tests PRIVATE Qt6::Core Qt6::Test)
add_test(NAME gamma_curve_tests COMMAND gamma_curve_tests)

qt_add_executable(modem_state_tests modem_state_test.cpp
    ../plugin/modem/src/modem_state.cpp)
target_include_directories(modem_state_tests PRIVATE ../plugin/modem/src)
target_link_libraries(modem_state_tests PRIVATE Qt6::Core Qt6::DBus Qt6::Test)
add_test(NAME modem_state_tests COMMAND modem_state_tests)
add_test(NAME display_preview_contracts COMMAND ${Python3_EXECUTABLE} ${CLAVIS_SOURCE_ROOT}/tests/test_display_preview.py)
qt_add_executable(niri_ipc_async_tests niri_ipc_async_test.cpp)
target_link_libraries(niri_ipc_async_tests PRIVATE ClavisNiriCore Qt6::Core Qt6::Network Qt6::Test)
add_test(NAME niri_ipc_async_tests COMMAND niri_ipc_async_tests)

qt_add_executable(niri_minimize_tests niri_minimize_test.cpp)
target_link_libraries(niri_minimize_tests PRIVATE ClavisNiri ClavisNiriCore Qt6::Core Qt6::Qml Qt6::Network Qt6::Test)
add_test(NAME niri_minimize_tests COMMAND niri_minimize_tests)

qt_add_executable(window_preview_cache_tests window_preview_cache_test.cpp)
target_link_libraries(window_preview_cache_tests PRIVATE ClavisWindowPreview Qt6::Gui Qt6::Qml Qt6::Test)
add_test(NAME window_preview_cache_tests COMMAND window_preview_cache_tests)

# Exercise actual SHM buffers and capture session lifetimes on a private socket.
pkg_check_modules(WaylandServer REQUIRED IMPORTED_TARGET wayland-server)
pkg_get_variable(TEST_WAYLAND_PROTOCOLS_DIR wayland-protocols pkgdatadir)
find_program(TEST_WAYLAND_SCANNER wayland-scanner REQUIRED)
set(preview_test_protocols)
foreach(protocol ext-foreign-toplevel-list ext-image-capture-source ext-image-copy-capture)
    set(xml "${TEST_WAYLAND_PROTOCOLS_DIR}/staging/${protocol}/${protocol}-v1.xml")
    set(header "${CMAKE_CURRENT_BINARY_DIR}/${protocol}-v1-server-protocol.h")
    set(code "${CMAKE_CURRENT_BINARY_DIR}/${protocol}-v1-protocol.c")
    add_custom_command(OUTPUT "${header}" "${code}"
        COMMAND ${TEST_WAYLAND_SCANNER} server-header "${xml}" "${header}"
        COMMAND ${TEST_WAYLAND_SCANNER} private-code "${xml}" "${code}"
        DEPENDS "${xml}" VERBATIM)
    list(APPEND preview_test_protocols "${header}" "${code}")
endforeach()
qt_add_executable(window_preview_protocol_tests window_preview_protocol_test.cpp ${preview_test_protocols})
target_include_directories(window_preview_protocol_tests PRIVATE ${CMAKE_CURRENT_BINARY_DIR})
target_link_libraries(window_preview_protocol_tests PRIVATE ClavisWindowPreview Qt6::Gui Qt6::Qml Qt6::Test PkgConfig::WaylandServer)
add_test(NAME window_preview_protocol_tests COMMAND window_preview_protocol_tests)

add_test(NAME release_contracts COMMAND ${Python3_EXECUTABLE} ${CLAVIS_SOURCE_ROOT}/tests/test_release.py)
add_test(NAME installer_contracts COMMAND ${Python3_EXECUTABLE} ${CLAVIS_SOURCE_ROOT}/tests/test_installer.py)

qt_add_executable(weather_location_tests weather_location_test.cpp)
target_link_libraries(weather_location_tests PRIVATE ClavisWeatherCore Qt6::Core Qt6::Network Qt6::Test)
add_test(NAME weather_location_tests COMMAND weather_location_tests)

add_test(NAME search_catalog_contracts COMMAND ${Python3_EXECUTABLE} ${CLAVIS_SOURCE_ROOT}/tests/test_search_catalog.py)

qt_add_executable(desktop_files_tests desktop_files_test.cpp)
target_include_directories(desktop_files_tests PRIVATE ${CLAVIS_SOURCE_ROOT}/core/plugin/files/src)
target_link_libraries(desktop_files_tests PRIVATE ClavisFiles Qt6::Core Qt6::Gui Qt6::Qml Qt6::Test)
add_test(NAME desktop_files_tests COMMAND desktop_files_tests)
set_tests_properties(desktop_files_tests PROPERTIES ENVIRONMENT "GIO_USE_VFS=local")

qt_add_executable(niri_icon_lookup_tests niri_icon_lookup_test.cpp)
target_link_libraries(niri_icon_lookup_tests PRIVATE ClavisNiriCore Qt6::Core Qt6::Test)
add_test(NAME niri_icon_lookup_tests COMMAND niri_icon_lookup_tests)

qt_add_executable(process_quit_tests process_quit_test.cpp)
target_include_directories(process_quit_tests PRIVATE ${CLAVIS_SOURCE_ROOT}/core/plugin/runtime/src)
target_link_libraries(process_quit_tests PRIVATE ClavisRuntime Qt6::Core Qt6::Test)
add_test(NAME process_quit_tests COMMAND process_quit_tests)
