find_package(Qt6 6.8 REQUIRED COMPONENTS DBus)

qt_add_library(ClavisModem SHARED)
qt_add_qml_module(ClavisModem
    URI Clavis.Modem
    SOURCES
        src/modem_state.h
        src/modem_state.cpp
        src/modem_backend.h
        src/modem_backend.cpp
    OUTPUT_DIRECTORY ${CLAVIS_QML_BUILD_DIR}/Clavis/Modem
)
set_target_properties(ClavisModem PROPERTIES
    LIBRARY_OUTPUT_DIRECTORY ${CLAVIS_QML_BUILD_DIR}/Clavis/Modem
    CXX_VISIBILITY_PRESET hidden
    VISIBILITY_INLINES_HIDDEN ON
)
target_include_directories(ClavisModem PRIVATE src)
target_link_libraries(ClavisModem PRIVATE Qt6::Core Qt6::Qml Qt6::DBus)
