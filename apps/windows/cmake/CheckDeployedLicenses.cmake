# Install-time check (docs/WINDOWS_PLAN.md §15): every Qt module deployed next to Fieldwork.exe must
# be on the LGPLv3 allowlist, no debug or GPL-only Qt binaries may ship, and the notices must exist.
# Run with -D PREFIX=<install prefix> -D ALLOWED=<;-list of Qt module names>.
cmake_minimum_required(VERSION 3.25)

file(GLOB qt_dlls LIST_DIRECTORIES false "${PREFIX}/bin/Qt6*.dll")
if(NOT qt_dlls)
    message(FATAL_ERROR "No Qt libraries in ${PREFIX}/bin")
endif()
set(modules "")
foreach(dll IN LISTS qt_dlls)
    cmake_path(GET dll STEM name)
    string(REGEX REPLACE "^Qt6" "" module "${name}")
    if(NOT module IN_LIST ALLOWED)
        message(FATAL_ERROR "Deployed Qt module ${module} is not on the LGPLv3 allowlist")
    endif()
    list(APPEND modules ${module})
endforeach()

file(GLOB_RECURSE plugin_dlls LIST_DIRECTORIES false "${PREFIX}/plugins/*.dll" "${PREFIX}/qml/*.dll")
foreach(dll IN LISTS plugin_dlls)
    cmake_path(GET dll FILENAME name)
    if(name MATCHES "^qmldbg_|d\.dll$")
        message(FATAL_ERROR "Debugging or debug plugin ${name} must not ship")
    endif()
endforeach()

foreach(notice LICENSE THIRD_PARTY_NOTICES.md Inter-OFL.txt LGPL-3.0.txt GPL-3.0.txt Swift-LICENSE.txt ICU-LICENSE.txt)
    if(NOT EXISTS "${PREFIX}/licenses/${notice}")
        message(FATAL_ERROR "Missing notice licenses/${notice}")
    endif()
endforeach()

list(LENGTH modules count)
list(LENGTH plugin_dlls plugins)
list(JOIN modules ", " joined)
message(STATUS "License check passed: ${count} Qt modules (${joined}) and ${plugins} plugins")
