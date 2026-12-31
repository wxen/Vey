# SPDX-License-Identifier: MIT
cmake_minimum_required(VERSION 3.20)
project(VeyClientChecks LANGUAGES CXX)
get_filename_component(ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../.." ABSOLUTE)
set(VENDOR "${ROOT}/vendor")
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
find_package(Threads REQUIRED)
enable_testing()

# Assertions are the contract checks in these executable fixtures.
if(MSVC)
    add_compile_options(/utf-8 /bigobj /EHsc /UNDEBUG /Zc:__cplusplus)
else()
    add_compile_options(-Wall -Wextra -Wpedantic -UNDEBUG)
endif()

add_library(client_engine STATIC
    ../native/engine.cpp
    "${VENDOR}/agents-sdk/src/agents.cpp"
    "${VENDOR}/ai-providers-sdk/src/ai_providers.cpp"
    "${VENDOR}/mcp-tools-sdk/src/tools.cpp")
# The legacy MSVC lambda processor can lose enclosing variables in the
# tool dispatcher after parsing a nested JSON initializer. Keep C++17.
if(CMAKE_CXX_COMPILER_ID STREQUAL "MSVC" AND MSVC_VERSION GREATER_EQUAL 1928)
    target_compile_options(client_engine PRIVATE /Zc:lambda)
endif()
target_include_directories(client_engine PUBLIC
    ../native "${VENDOR}" "${VENDOR}/agents-sdk/include"
    "${VENDOR}/ai-providers-sdk/include" "${VENDOR}/mcp-tools-sdk/include")
target_link_libraries(client_engine PUBLIC Threads::Threads)

foreach(fixture IN ITEMS engine fixture outbound catalog memory-revocation chat-corrections sustained reply-release)
    add_executable("${fixture}" "${fixture}.cpp")
    target_link_libraries("${fixture}" PRIVATE client_engine)
endforeach()
# Keep the standalone CMake harness usable by the offline Android policy tests.
if(EXISTS "${ROOT}/platforms/android/tests/demo-driver.cpp" AND NOT WIN32)
    add_executable(demo-driver "${ROOT}/platforms/android/tests/demo-driver.cpp")
    target_link_libraries(demo-driver PRIVATE client_engine)
endif()
foreach(check IN ITEMS engine catalog memory-revocation chat-corrections sustained reply-release)
    add_test(NAME "client-${check}" COMMAND "${check}")
    set_tests_properties("client-${check}" PROPERTIES TIMEOUT 120)
endforeach()
if(EXISTS "${ROOT}/platforms/windows/tests/reply-wake.cpp")
    add_executable(reply-wake "${ROOT}/platforms/windows/tests/reply-wake.cpp")
    target_link_libraries(reply-wake PRIVATE Threads::Threads)
    add_test(NAME client-reply-wake COMMAND reply-wake)
endif()
if(EXISTS "${ROOT}/platforms/windows/tests/speech-policy.cpp")
    add_executable(speech-policy "${ROOT}/platforms/windows/tests/speech-policy.cpp")
    add_test(NAME client-speech-policy COMMAND speech-policy)
endif()
if(EXISTS "${ROOT}/platforms/windows/tests/recordings.cpp")
    add_executable(windows-recordings "${ROOT}/platforms/windows/tests/recordings.cpp")
    target_include_directories(windows-recordings PRIVATE "${VENDOR}")
    target_link_libraries(windows-recordings PRIVATE Threads::Threads)
    add_test(NAME client-windows-recordings COMMAND windows-recordings)
    set_tests_properties(client-windows-recordings PROPERTIES TIMEOUT 30)
endif()
if(WIN32)
    # Reuse the actual platform implementation. The only substitution here is
    # a test-owned directory in place of the application's data directory.
    set(WIN "${ROOT}/platforms/windows/src")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${WIN}/records.cpp")
    file(READ "${WIN}/records.cpp" RECORDS)
    string(FIND "${RECORDS}" "fs::path directory() {" ENTRY)
    string(FIND "${RECORDS}" "fs::path executableDir() {" EXIT)
    if(ENTRY LESS 1 OR EXIT LESS_EQUAL ENTRY)
        message(FATAL_ERROR "Review the Windows profile boundary before running fixtures")
    endif()
    string(SUBSTRING "${RECORDS}" 0 ${ENTRY} PREFIX)
    string(SUBSTRING "${RECORDS}" ${EXIT} -1 SUFFIX)
    set(STAGED "${PREFIX}${SUFFIX}")
    if(STAGED MATCHES "SHGetKnownFolderPath|FOLDERID_LocalAppData")
        message(FATAL_ERROR "Production profile resolution still present in test sources")
    endif()
    file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/test-records.cpp" "${STAGED}")
    add_executable(win32_io "${ROOT}/platforms/windows/tests/offline.cpp"
        "${CMAKE_CURRENT_BINARY_DIR}/test-records.cpp" "${WIN}/photo.cpp")
    target_include_directories(win32_io PRIVATE "${WIN}")
    target_compile_definitions(win32_io PRIVATE UNICODE _UNICODE)
    target_link_libraries(win32_io PRIVATE client_engine windowscodecs crypt32 user32 shell32 ole32 uuid)
    add_test(NAME win32-files-and-photos COMMAND win32_io "${ROOT}/brand/Icon.png")
    set_tests_properties(win32-files-and-photos PROPERTIES TIMEOUT 60)
endif()

# The JS drivers exercise the actual app renderer and native executable,
# with synthetic storage and transport. No browser or account is required.
find_program(NODE node REQUIRED)
foreach(suite IN ITEMS catalog revocation controls context context-window web history saved-search orchestration grants progress message-cache numeric-markdown turn-controls read-aloud dictation recordings android-dictation windows-recordings)
    set(params "")
    if(suite STREQUAL "context-window" OR suite STREQUAL "history")
        set(params "--large")
    endif()
    add_test(NAME "renderer-${suite}"
        COMMAND "${CMAKE_COMMAND}" -E env "VEY_TEST_DIR=$<TARGET_FILE_DIR:outbound>"
        "${NODE}" "${CMAKE_CURRENT_SOURCE_DIR}/${suite}.cjs" ${params})
    set_tests_properties("renderer-${suite}" PROPERTIES TIMEOUT 180 WORKING_DIRECTORY "${ROOT}")
endforeach()
