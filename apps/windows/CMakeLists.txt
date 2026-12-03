cmake_minimum_required(VERSION 3.28)

file(READ "${CMAKE_CURRENT_SOURCE_DIR}/qt-version.txt" FW_QT_VERSION)
string(STRIP "${FW_QT_VERSION}" FW_QT_VERSION)

project(Fieldwork VERSION 0.1.0 DESCRIPTION "Fieldwork for Windows" LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
# The dynamic MSVC runtime (/MD), as Qt and the Swift runtime use.
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
add_compile_options(/W4 /permissive- /utf-8 /Zc:__cplusplus)

include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/FieldworkCore.cmake")

# fw_interop: C++ over the C ABI, no Qt.
add_library(fw_interop STATIC src/interop/fw/core.cpp src/interop/fw/core.hpp)
target_include_directories(fw_interop PUBLIC src/interop)
target_link_libraries(fw_interop PUBLIC Fieldwork::Core)

enable_testing()
add_executable(fw_contract_test tests/contract/contract_test.cpp)
target_link_libraries(fw_contract_test PRIVATE fw_interop)
fw_deploy_swift_runtime(fw_contract_test)
add_test(NAME contract COMMAND fw_contract_test)

option(FW_BUILD_APP "Build the Qt application" ON)
if(FW_BUILD_APP)
    include(cmake/FieldworkApp.cmake)
endif()
