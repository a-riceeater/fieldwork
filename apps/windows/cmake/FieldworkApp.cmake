# The Qt Quick application target (included from CMakeLists.txt so paths are relative to apps/windows).
find_package(Qt6 ${FW_QT_VERSION} EXACT REQUIRED COMPONENTS Core Gui Qml Quick QuickTemplates2 QuickShapes ShaderTools)
qt_standard_project_setup(REQUIRES ${FW_QT_VERSION})

# Only LGPLv3 Qt modules may be linked (docs/WINDOWS_PLAN.md §3).
set(FW_QT_ALLOWED Core Gui Qml QmlModels QmlMeta QmlWorkerScript Network OpenGL Quick QuickControls2
    QuickControls2Basic QuickTemplates2 QuickLayouts QuickShapes QuickEffects QuickDialogs2 Svg ShaderTools)

qt_add_executable(Fieldwork WIN32
    src/app/main.cpp
    src/models/EditorBridge.cpp src/models/EditorBridge.hpp
    src/rendering/FieldCanvasItem.cpp src/rendering/FieldCanvasItem.hpp
    src/rendering/GlyphAtlas.cpp src/rendering/GlyphAtlas.hpp
    src/rendering/Materials.cpp src/rendering/Materials.hpp
    src/rendering/TimelineItem.cpp src/rendering/TimelineItem.hpp)
# The generated QML type registrations include headers by file name.
target_include_directories(Fieldwork PRIVATE src src/models src/rendering)
target_link_libraries(Fieldwork PRIVATE fw_interop Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick)

# QML files live in qml/ but load from the module root (loadFromModule("Fieldwork", "Main")).
set(FW_QML_FILES
    qml/Main.qml
    qml/style/Theme.qml
    qml/components/CanvasToolCluster.qml qml/components/FwButton.qml qml/components/FwFact.qml
    qml/components/FwIconButton.qml qml/components/FwNumericField.qml qml/components/FwRow.qml
    qml/components/FwSection.qml qml/components/FwSegment.qml qml/components/FwSegmented.qml
    qml/components/FwSplitter.qml qml/components/FwTextField.qml qml/components/FwToolTip.qml
    qml/components/Icon.qml
    qml/views/InspectorView.qml qml/views/NavigatorView.qml qml/views/StatusBarView.qml
    qml/views/TimelinePanel.qml qml/views/ToolbarView.qml)
foreach(file IN LISTS FW_QML_FILES)
    cmake_path(GET file FILENAME name)
    set_source_files_properties(${file} PROPERTIES QT_RESOURCE_ALIAS ${name})
endforeach()
set_source_files_properties(qml/style/Theme.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
qt_add_qml_module(Fieldwork
    URI Fieldwork
    QML_FILES ${FW_QML_FILES})

# Inter (SIL OFL 1.1), the interface font on Windows.
qt_add_resources(Fieldwork "fonts"
    PREFIX "/fonts"
    BASE resources/fonts
    FILES resources/fonts/Inter-Regular.ttf resources/fonts/Inter-Medium.ttf
          resources/fonts/Inter-SemiBold.ttf resources/fonts/Inter-Bold.ttf)

qt_add_shaders(Fieldwork "fieldwork_shaders"
    BATCHABLE
    PREFIX "/shaders"
    BASE shaders
    FILES
        shaders/dot.vert shaders/dot.frag
        shaders/stroke.vert shaders/stroke.frag
        shaders/atlas.vert shaders/atlas.frag)

fw_deploy_swift_runtime(Fieldwork)

# Fails the configure step if a linked Qt library is outside the allowlist.
get_target_property(links Fieldwork LINK_LIBRARIES)
foreach(lib IN LISTS links)
    if(lib MATCHES "^Qt6::(.+)$" AND NOT CMAKE_MATCH_1 IN_LIST FW_QT_ALLOWED)
        message(FATAL_ERROR "Qt module ${CMAKE_MATCH_1} is not on the LGPLv3 allowlist")
    endif()
endforeach()
