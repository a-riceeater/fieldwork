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

# fw_audio: Media Foundation decoding and the WASAPI clock, no Qt.
add_library(fw_audio STATIC src/audio/AudioDecoder.cpp src/audio/AudioDecoder.hpp src/audio/WasapiOutput.cpp src/audio/WasapiOutput.hpp)
target_include_directories(fw_audio PUBLIC src/audio)
target_compile_definitions(fw_audio PUBLIC WIN32_LEAN_AND_MEAN NOMINMAX)
target_link_libraries(fw_audio PUBLIC mfplat mfreadwrite mfuuid ole32 avrt shlwapi)

enable_testing()
add_executable(fw_contract_test tests/contract/contract_test.cpp)
target_link_libraries(fw_contract_test PRIVATE fw_interop)
fw_deploy_swift_runtime(fw_contract_test)
add_test(NAME contract COMMAND fw_contract_test)

# MP3 encoder delay trimming against a LAME-tagged fixture (decodes only; no audio device).
add_executable(fw_mp3_gapless_test tests/audio/mp3_gapless_test.cpp)
target_link_libraries(fw_mp3_gapless_test PRIVATE fw_audio)
add_test(NAME mp3_gapless COMMAND fw_mp3_gapless_test ${CMAKE_CURRENT_SOURCE_DIR}/tests/audio/fixtures)

# Plays (silently) through the default device for --seconds; run by hand, not by ctest.
add_executable(fw_audio_probe tests/audio/audio_probe.cpp)
target_link_libraries(fw_audio_probe PRIVATE fw_audio)

option(FW_BUILD_APP "Build the Qt application" ON)
if(FW_BUILD_APP)
    include(cmake/FieldworkApp.cmake)
endif()
