# CMP0207 (newer CMake) normalizes paths in file(GET_RUNTIME_DEPENDENCIES); older CMake does not know it.
if(POLICY CMP0207)
    cmake_policy(SET CMP0207 NEW)
endif()
# cmake -D CORE_DLL=... -D RUNTIME_DIR=... -D DESTINATION=... -P CopySwiftRuntime.cmake
# Copies FieldworkCore.dll and every DLL it reaches that lives in the Swift runtime directory.
# System DLLs and the API sets resolve from Windows and are not copied.

file(GET_RUNTIME_DEPENDENCIES
    LIBRARIES "${CORE_DLL}"
    RESOLVED_DEPENDENCIES_VAR resolved
    UNRESOLVED_DEPENDENCIES_VAR unresolved
    DIRECTORIES "${RUNTIME_DIR}"
    PRE_EXCLUDE_REGEXES "^api-ms-" "^ext-ms-"
    POST_INCLUDE_REGEXES "^${RUNTIME_DIR}"
    POST_EXCLUDE_REGEXES ".*[Ss]ystem32.*")

set(files "${CORE_DLL}")
foreach(dll IN LISTS resolved)
    cmake_path(GET dll PARENT_PATH parent)
    cmake_path(COMPARE "${parent}" EQUAL "${RUNTIME_DIR}" inside)
    if(inside)
        list(APPEND files "${dll}")
    endif()
endforeach()
file(COPY ${files} DESTINATION "${DESTINATION}")
list(LENGTH files n)
math(EXPR n "${n} - 1")
message(STATUS "Copied FieldworkCore and ${n} runtime files to ${DESTINATION}")
