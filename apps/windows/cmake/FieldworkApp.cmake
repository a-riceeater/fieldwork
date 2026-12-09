# The Qt Quick application target (included from CMakeLists.txt so paths are relative to apps/windows).
find_package(Qt6 ${FW_QT_VERSION} EXACT REQUIRED COMPONENTS Core Gui Qml Quick QuickTemplates2 QuickShapes QuickEffects ShaderTools)
qt_standard_project_setup(REQUIRES ${FW_QT_VERSION})

# Only LGPLv3 Qt modules may be linked or deployed (docs/WINDOWS_PLAN.md §3).
set(FW_QT_ALLOWED Core Gui Qml QmlModels QmlMeta QmlWorkerScript Network OpenGL Quick QuickControls2
    QuickControls2Basic QuickTemplates2 QuickLayouts QuickShapes QuickEffects QuickDialogs2 Svg ShaderTools)
# QtQuick.Dialogs brings its non-native fallback, Qt.labs.folderlistmodel and every Qt Quick Controls
# style. Qt's SBOM (qtdeclarative-<version>.spdx.json) declares each LGPL-3.0-only or GPL or commercial.
list(APPEND FW_QT_ALLOWED LabsFolderListModel QuickDialogs2QuickImpl QuickDialogs2Utils QuickNativeStyle QuickControls2Impl
    QuickControls2BasicStyleImpl QuickControls2FluentWinUI3 QuickControls2FluentWinUI3StyleImpl QuickControls2Fusion
    QuickControls2FusionStyleImpl QuickControls2Imagine QuickControls2ImagineStyleImpl QuickControls2Material
    QuickControls2MaterialStyleImpl QuickControls2Universal QuickControls2UniversalStyleImpl QuickControls2Windows
    QuickControls2WindowsStyleImpl)

qt_add_executable(Fieldwork WIN32
    src/app/main.cpp
    src/app/AppController.cpp src/app/AppController.hpp
    src/app/DocumentController.cpp src/app/DocumentController.hpp
    src/app/FileAccess.cpp src/app/FileAccess.hpp
    src/audio/AudioPlayer.cpp src/audio/AudioPlayer.hpp
    src/models/EditorBridge.cpp src/models/EditorBridge.hpp
    src/models/DrillImportController.cpp src/models/DrillImportController.hpp
    src/platform/PdfRasterizer.cpp src/platform/PdfRasterizer.hpp
    src/platform/SystemPreferences.cpp src/platform/SystemPreferences.hpp
    src/platform/SingleInstance.cpp src/platform/SingleInstance.hpp
    src/platform/CanvasAccessibility.cpp src/platform/CanvasAccessibility.hpp
    src/rendering/CanvasOverlay.cpp src/rendering/CanvasOverlay.hpp
    src/rendering/FieldCanvasItem.cpp src/rendering/FieldCanvasItem.hpp
    src/rendering/GlyphAtlas.cpp src/rendering/GlyphAtlas.hpp
    src/rendering/Materials.cpp src/rendering/Materials.hpp
    src/rendering/TimelineItem.cpp src/rendering/TimelineItem.hpp)
# The icon and version resource (Explorer, the taskbar, every window and the installer).
set(FW_ICON_PATH "${CMAKE_CURRENT_SOURCE_DIR}/resources/fieldwork.ico")
configure_file(resources/Fieldwork.rc.in "${CMAKE_CURRENT_BINARY_DIR}/Fieldwork.rc" @ONLY)
target_sources(Fieldwork PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/Fieldwork.rc")
# The generated QML type registrations include headers by file name.
target_include_directories(Fieldwork PRIVATE src src/app src/models src/rendering)
target_link_libraries(Fieldwork PRIVATE fw_interop fw_audio windowsapp d3d11 d2d1 dxgi Windows.Data.Pdf Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick)

# QML files live in qml/ but load from the module root (loadFromModule("Fieldwork", "Main")).
set(FW_QML_FILES
    qml/Main.qml qml/WelcomeWindow.qml qml/OpenProgressWindow.qml qml/MessageWindow.qml qml/ImportDrillWindow.qml
    qml/views/ImportReportDialog.qml
    qml/views/NewShowFlow.qml qml/views/MenuBarView.qml qml/views/SettingsDialog.qml qml/views/ProjectSettingsDialog.qml qml/views/ExportDialog.qml
    qml/components/FwDialog.qml qml/components/FwBanner.qml qml/components/FieldThumbnail.qml
    qml/style/Theme.qml
    qml/components/CanvasToolCluster.qml qml/components/FwButton.qml qml/components/FwCapsuleTabs.qml
    qml/components/FwCaption.qml qml/components/FwChip.qml qml/components/FwFact.qml qml/components/FwGlass.qml
    qml/components/FwIconButton.qml qml/components/FwMenu.qml qml/components/FwMenuButton.qml
    qml/components/FwMenuButtonSmall.qml qml/components/FwNumberField.qml qml/components/FwPanel.qml
    qml/components/FwRow.qml qml/components/FwSection.qml qml/components/FwSplitter.qml qml/components/FwStepper.qml
    qml/components/FwTextField.qml qml/components/FwToolPicker.qml qml/components/FwToolTip.qml
    qml/components/Icon.qml qml/components/FwSpinner.qml qml/components/SymbolGlyph.qml qml/components/SymbolPicker.qml qml/components/FwCheck.qml
    qml/views/ArrangeButtons.qml qml/views/CanvasBars.qml qml/views/TimingSection.qml qml/views/RosterDialogs.qml
    qml/views/EditorPrompts.qml qml/views/CoachMark.qml qml/views/FocusPlaybackBar.qml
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

# The bundled 3du converter sits beside Fieldwork.exe (ConverterLocator). scripts/build-converter.sh
# stages it in build/converter/; without it, Import Drill explains that the converter is missing.
set(FW_CONVERTER_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../build/converter")
set(FW_CONVERTER_FILES "${FW_CONVERTER_DIR}/3du-converter.exe" "${FW_CONVERTER_DIR}/3du-converter-build.json")
if(EXISTS "${FW_CONVERTER_DIR}/3du-converter.exe")
    add_custom_command(TARGET Fieldwork POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different ${FW_CONVERTER_FILES} "$<TARGET_FILE_DIR:Fieldwork>"
        COMMENT "Copying the 3du converter next to Fieldwork.exe"
        VERBATIM)
    install(FILES ${FW_CONVERTER_FILES} DESTINATION bin)
else()
    message(WARNING "build/converter/3du-converter.exe is missing; run scripts/build-converter.sh to bundle Import Drill's converter")
endif()

# Copy Qt next to the built exe too, so the build directory runs on a double-click. windeployqt
# copies only files that changed, so incremental builds stay fast.
option(FW_DEPLOY_QT_ON_BUILD "Copy the Qt runtime next to Fieldwork.exe after each build" ON)
if(FW_DEPLOY_QT_ON_BUILD)
    add_custom_command(TARGET Fieldwork POST_BUILD
        COMMAND "$<TARGET_FILE:Qt6::windeployqt>" --qmldir "${CMAKE_CURRENT_SOURCE_DIR}/qml"
                --no-translations --no-compiler-runtime --no-system-d3d-compiler --no-opengl-sw
                --no-system-dxc-compiler --skip-plugin-types qmltooling,generic,networkinformation,tls
                --verbose 0 "$<TARGET_FILE:Fieldwork>"
        COMMENT "Copying the Qt runtime next to Fieldwork.exe"
        VERBATIM)
endif()

# Fails the configure step if a linked Qt library is outside the allowlist.
get_target_property(links Fieldwork LINK_LIBRARIES)
foreach(lib IN LISTS links)
    if(lib MATCHES "^Qt6::(.+)$" AND NOT CMAKE_MATCH_1 IN_LIST FW_QT_ALLOWED)
        message(FATAL_ERROR "Qt module ${CMAKE_MATCH_1} is not on the LGPLv3 allowlist")
    endif()
endforeach()

# Installed layout: bin/ holds Fieldwork.exe, Qt (windeployqt through Qt's deploy API),
# FieldworkCore.dll and the Swift runtime it reaches; licenses/ holds the notices.
install(TARGETS Fieldwork RUNTIME DESTINATION bin)
qt_generate_deploy_qml_app_script(
    TARGET Fieldwork
    OUTPUT_SCRIPT fw_deploy_script
    NO_TRANSLATIONS
    DEPLOY_TOOL_OPTIONS --no-compiler-runtime --no-system-d3d-compiler --no-opengl-sw --no-system-dxc-compiler
                        --skip-plugin-types qmltooling,generic,networkinformation,tls)
install(SCRIPT ${fw_deploy_script})
install(CODE "execute_process(COMMAND \"${CMAKE_COMMAND}\"
    -D \"CORE_DLL=${FW_CORE_DLL}\"
    -D \"RUNTIME_DIR=${FW_SWIFT_RUNTIME_DIR}\"
    -D \"DESTINATION=\${CMAKE_INSTALL_PREFIX}/bin\"
    -P \"${CMAKE_CURRENT_LIST_DIR}/CopySwiftRuntime.cmake\" COMMAND_ERROR_IS_FATAL ANY)")
install(FILES "${FW_REPO_ROOT}/LICENSE" "${FW_REPO_ROOT}/THIRD_PARTY_NOTICES.md" resources/fonts/Inter-OFL.txt
              resources/licenses/LGPL-3.0.txt resources/licenses/GPL-3.0.txt
              resources/licenses/Swift-LICENSE.txt resources/licenses/ICU-LICENSE.txt
        DESTINATION licenses)
# Qt's software bills of materials carry the attributions of its bundled third-party code.
install(FILES "${QT6_INSTALL_PREFIX}/sbom/qtbase-${FW_QT_VERSION}.spdx.json"
              "${QT6_INSTALL_PREFIX}/sbom/qtdeclarative-${FW_QT_VERSION}.spdx.json"
              "${QT6_INSTALL_PREFIX}/sbom/qtsvg-${FW_QT_VERSION}.spdx.json"
        DESTINATION licenses/qt)
install(CODE "execute_process(COMMAND \"${CMAKE_COMMAND}\"
    -D \"PREFIX=\${CMAKE_INSTALL_PREFIX}\"
    -D \"ALLOWED=${FW_QT_ALLOWED}\"
    -P \"${CMAKE_CURRENT_LIST_DIR}/CheckDeployedLicenses.cmake\" COMMAND_ERROR_IS_FATAL ANY)")

# Packages (docs/WINDOWS_PLAN.md §17): a portable ZIP and a per-machine MSI built by the WiX .NET
# tool (scripts/package-windows.ps1 installs WiX 5 into build/tools). The MSI adds a Start menu
# shortcut, opens .fieldwork shows and offers Fieldwork under Open with for .3du drills.
set(CPACK_PACKAGE_NAME Fieldwork)
set(CPACK_PACKAGE_VENDOR Fieldwork)
set(CPACK_PACKAGE_DESCRIPTION_SUMMARY "Marching band drill design")
set(CPACK_PACKAGE_HOMEPAGE_URL "https://github.com/a-riceeater/fieldwork")
set(CPACK_PACKAGE_FILE_NAME "Fieldwork-${PROJECT_VERSION}-windows-x64")
set(CPACK_PACKAGE_INSTALL_DIRECTORY Fieldwork)
set(CPACK_PACKAGE_EXECUTABLES Fieldwork Fieldwork)
set(CPACK_GENERATOR ZIP WIX)
set(CPACK_INCLUDE_TOPLEVEL_DIRECTORY ON)
set(CPACK_PACKAGE_DIRECTORY "${CMAKE_BINARY_DIR}/package")
# WiX shows the license from a .txt or .rtf file.
configure_file("${FW_REPO_ROOT}/LICENSE" "${CMAKE_CURRENT_BINARY_DIR}/License.txt" COPYONLY)
set(CPACK_RESOURCE_FILE_LICENSE "${CMAKE_CURRENT_BINARY_DIR}/License.txt")
set(CPACK_WIX_VERSION 4)
# Never change: Windows Installer finds older Fieldwork installs to upgrade by this code.
set(CPACK_WIX_UPGRADE_GUID "91018CD8-0025-4AB5-B29C-E3233936D56B")
set(CPACK_WIX_PRODUCT_ICON "${FW_ICON_PATH}")
set(CPACK_WIX_PROGRAM_MENU_FOLDER .)
set(CPACK_WIX_INSTALL_SCOPE perMachine)
set(CPACK_WIX_ARCHITECTURE x64)
set(CPACK_WIX_PATCH_FILE "${CMAKE_CURRENT_SOURCE_DIR}/packaging/associations.xml")
set(CPACK_PROJECT_CONFIG_FILE "${CMAKE_CURRENT_SOURCE_DIR}/packaging/CPackOptions.cmake")
set(CPACK_WIX_PROPERTY_ARPURLINFOABOUT "${CPACK_PACKAGE_HOMEPAGE_URL}")
include(CPack)

# Renderer goldens: Fieldwork.exe draws the fixtures and the canvas is compared with the committed
# PNGs (FIELDWORK_UPDATE_GOLDENS=1 rewrites them). It opens windows, so it carries the gui label:
# `ctest -LE gui` skips it.
add_executable(fw_render_golden_test tests/rendering/render_golden_test.cpp)
target_link_libraries(fw_render_golden_test PRIVATE Qt6::Core Qt6::Gui)
add_dependencies(fw_render_golden_test Fieldwork)
add_test(NAME render_goldens
         COMMAND fw_render_golden_test "$<TARGET_FILE:Fieldwork>" "${FW_REPO_ROOT}"
                 "${CMAKE_CURRENT_SOURCE_DIR}/tests/rendering/goldens" "${CMAKE_CURRENT_BINARY_DIR}/render-goldens")
set_tests_properties(render_goldens PROPERTIES LABELS gui TIMEOUT 600)

# One Fieldwork per session and profile: later launches hand their shows to the running one.
add_executable(fw_single_instance_test tests/app/single_instance_test.cpp)
target_link_libraries(fw_single_instance_test PRIVATE Qt6::Core user32)
add_dependencies(fw_single_instance_test Fieldwork)
add_test(NAME single_instance COMMAND fw_single_instance_test "$<TARGET_FILE:Fieldwork>" "${FW_REPO_ROOT}")
set_tests_properties(single_instance PROPERTIES LABELS gui TIMEOUT 180)
