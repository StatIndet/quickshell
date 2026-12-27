qt_add_library(ClavisRuntime SHARED)

set_target_properties(ClavisRuntime PROPERTIES
    LIBRARY_OUTPUT_DIRECTORY ${CLAVIS_QML_BUILD_DIR}/Clavis/Runtime
)

qt_add_qml_module(ClavisRuntime
    URI Clavis.Runtime
    SOURCES
        src/process_quit.h
        src/process_quit.cpp
        src/horizontal_wheel_area.h
        src/horizontal_wheel_area.cpp
        src/backlight_state.h
        src/backlight_state.cpp
        src/config_file_watch.h
        src/config_file_watch.cpp
        src/clavis_build_info.h
        src/clavis_build_info.cpp
        src/clavis_file_system.h
        src/clavis_file_system.cpp
        src/icon_theme_controller.h
        src/icon_theme_controller.cpp
    OUTPUT_DIRECTORY ${CLAVIS_QML_BUILD_DIR}/Clavis/Runtime
)

target_include_directories(ClavisRuntime PRIVATE
    src
    ${CMAKE_BINARY_DIR}/generated
)

target_link_libraries(ClavisRuntime PRIVATE
    ClavisRuntimeCore
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
    ${CMAKE_DL_LIBS}
)

qt_add_shaders(ClavisRuntime "clavis_palette_shaders"
    PREFIX "/clavis/shaders"
    BASE "${CLAVIS_SOURCE_ROOT}/assets/shaders"
    # Integer grain hashing requires GLSL integer/bitwise operations.
    GLSL "300es,150"
    FILES "${CLAVIS_SOURCE_ROOT}/assets/shaders/zen-palette.frag"
)

qt_add_shaders(ClavisRuntime "clavis_dock_shaders"
    PREFIX "/clavis/shaders"
    BASE "${CLAVIS_SOURCE_ROOT}/assets/shaders"
    FILES "${CLAVIS_SOURCE_ROOT}/assets/shaders/dock-minimize.frag"
)

# GTK 3 can already be loaded into Quickshell by Qt's platform theme.
pkg_check_modules(Gtk4 REQUIRED IMPORTED_TARGET gtk4>=4.14 gio-unix-2.0)
add_executable(clavis-gtk-window-controls gtk/window_controls.cpp)
target_link_libraries(clavis-gtk-window-controls PRIVATE PkgConfig::Gtk4 Qt6::Core)
set_target_properties(clavis-gtk-window-controls PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CLAVIS_QML_BUILD_DIR}/Clavis/Runtime"
)
add_dependencies(ClavisRuntime clavis-gtk-window-controls)
install(TARGETS clavis-gtk-window-controls
    RUNTIME DESTINATION "${CLAVIS_QML_INSTALL_DIR}/Clavis/Runtime")
