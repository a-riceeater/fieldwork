# Builds the Swift FieldworkCore DLL with SwiftPM and imports it as `Fieldwork::Core`.
# The Swift runtime DLLs it needs are found through `swift -print-target-info` and copied next
# to executables by fw_deploy_swift_runtime().

set(FW_REPO_ROOT "${CMAKE_CURRENT_LIST_DIR}/../../..")
cmake_path(NORMAL_PATH FW_REPO_ROOT)
set(FW_BRIDGE_PACKAGE "${FW_REPO_ROOT}/packages/DrillBridge")

find_program(FW_SWIFT_EXECUTABLE swift REQUIRED)

# Swift release builds of the core regardless of the C++ configuration: the core is never
# debugged from Visual Studio, and the debug Swift build is much slower to evaluate frames.
execute_process(
    COMMAND "${FW_SWIFT_EXECUTABLE}" build -c release --product FieldworkCore --package-path "${FW_BRIDGE_PACKAGE}" --show-bin-path
    OUTPUT_VARIABLE FW_SWIFT_BIN_DIR OUTPUT_STRIP_TRAILING_WHITESPACE
    RESULT_VARIABLE result)
if(NOT result EQUAL 0 OR FW_SWIFT_BIN_DIR STREQUAL "")
    message(FATAL_ERROR "Could not ask SwiftPM for the FieldworkCore output directory")
endif()
cmake_path(SET FW_SWIFT_BIN_DIR NORMALIZE "${FW_SWIFT_BIN_DIR}")

execute_process(COMMAND "${FW_SWIFT_EXECUTABLE}" -print-target-info OUTPUT_VARIABLE info RESULT_VARIABLE result)
if(NOT result EQUAL 0)
    message(FATAL_ERROR "swift -print-target-info failed")
endif()
string(JSON count LENGTH "${info}" paths runtimeLibraryPaths)
math(EXPR last "${count} - 1")
foreach(i RANGE ${last})
    string(JSON candidate GET "${info}" paths runtimeLibraryPaths ${i})
    if(EXISTS "${candidate}/swiftCore.dll")
        cmake_path(SET FW_SWIFT_RUNTIME_DIR NORMALIZE "${candidate}")
        break()
    endif()
endforeach()
if(NOT FW_SWIFT_RUNTIME_DIR)
    message(FATAL_ERROR "No Swift runtime directory with swiftCore.dll was found")
endif()
message(STATUS "FieldworkCore: ${FW_SWIFT_BIN_DIR}")
message(STATUS "Swift runtime: ${FW_SWIFT_RUNTIME_DIR}")

set(FW_CORE_DLL "${FW_SWIFT_BIN_DIR}/FieldworkCore.dll")
set(FW_CORE_LIB "${FW_SWIFT_BIN_DIR}/FieldworkCore.lib")

file(GLOB_RECURSE FW_SWIFT_SOURCES CONFIGURE_DEPENDS
    "${FW_REPO_ROOT}/packages/DrillBridge/Sources/*.swift"
    "${FW_REPO_ROOT}/packages/DrillCore/Sources/*.swift"
    "${FW_REPO_ROOT}/packages/DrillTiming/Sources/*.swift"
    "${FW_REPO_ROOT}/packages/DrillDocument/Sources/*.swift"
    "${FW_REPO_ROOT}/packages/FieldworkEditor/Sources/*.swift")

add_custom_command(
    OUTPUT "${FW_CORE_DLL}" "${FW_CORE_LIB}"
    COMMAND "${FW_SWIFT_EXECUTABLE}" build -c release --product FieldworkCore --package-path "${FW_BRIDGE_PACKAGE}"
    DEPENDS ${FW_SWIFT_SOURCES}
    COMMENT "Building FieldworkCore.dll with SwiftPM"
    USES_TERMINAL VERBATIM)
add_custom_target(fieldwork_core_swift DEPENDS "${FW_CORE_DLL}" "${FW_CORE_LIB}")

add_library(fieldwork_core SHARED IMPORTED GLOBAL)
set_target_properties(fieldwork_core PROPERTIES
    IMPORTED_LOCATION "${FW_CORE_DLL}"
    IMPORTED_IMPLIB "${FW_CORE_LIB}"
    INTERFACE_INCLUDE_DIRECTORIES "${FW_BRIDGE_PACKAGE}/include")
add_dependencies(fieldwork_core fieldwork_core_swift)
add_library(Fieldwork::Core ALIAS fieldwork_core)

# Copies FieldworkCore.dll and the Swift runtime DLLs it reaches (transitively) next to `target`.
function(fw_deploy_swift_runtime target)
    add_custom_command(TARGET ${target} POST_BUILD
        COMMAND "${CMAKE_COMMAND}"
            -D "CORE_DLL=${FW_CORE_DLL}"
            -D "RUNTIME_DIR=${FW_SWIFT_RUNTIME_DIR}"
            -D "DESTINATION=$<TARGET_FILE_DIR:${target}>"
            -P "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/CopySwiftRuntime.cmake"
        VERBATIM)
endfunction()
