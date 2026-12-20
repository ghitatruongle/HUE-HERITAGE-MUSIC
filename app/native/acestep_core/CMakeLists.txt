cmake_minimum_required(VERSION 3.19)
project(acestep_local LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

option(ACESTEP_BUILD_ANDROID_JNI "Build Android JNI bridge library" OFF)
set(ACESTEP_SOURCE_DIR "" CACHE PATH "Path to patched acestep.cpp checkout")

if(NOT ACESTEP_SOURCE_DIR OR NOT EXISTS "${ACESTEP_SOURCE_DIR}/src/pipeline-synth.cpp")
    message(FATAL_ERROR "Set ACESTEP_SOURCE_DIR to prepared acestep.cpp checkout")
endif()

find_package(Threads REQUIRED)

if(MSVC)
    add_compile_definitions(_CRT_SECURE_NO_WARNINGS NOMINMAX WIN32_LEAN_AND_MEAN)
endif()

set(ACESTEP_OUT_DIR "${CMAKE_BINARY_DIR}/out")
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY "${ACESTEP_OUT_DIR}")
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY "${ACESTEP_OUT_DIR}")
foreach(CFG IN ITEMS Debug Release RelWithDebInfo MinSizeRel)
    string(TOUPPER "${CFG}" CFG_UP)
    set(CMAKE_RUNTIME_OUTPUT_DIRECTORY_${CFG_UP} "${ACESTEP_OUT_DIR}")
    set(CMAKE_LIBRARY_OUTPUT_DIRECTORY_${CFG_UP} "${ACESTEP_OUT_DIR}")
endforeach()

add_compile_definitions(GGML_MAX_NAME=128)

if(NOT MSVC AND NOT GGML_SYCL AND NOT ANDROID)
    add_compile_definitions($<$<NOT:$<CONFIG:Debug>>:_FORTIFY_SOURCE=2>)
endif()

set(VERSION_OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/version.h")
add_custom_target(acestep_local_version ALL
    COMMAND "${CMAKE_COMMAND}" "-DSRC_DIR=${ACESTEP_SOURCE_DIR}" "-DOUTPUT=${VERSION_OUTPUT}"
            -P "${ACESTEP_SOURCE_DIR}/tools/version.cmake"
    BYPRODUCTS "${VERSION_OUTPUT}"
)

set(GGML_SOURCE_DIR "${ACESTEP_SOURCE_DIR}/ggml" CACHE PATH "ggml source tree" FORCE)
add_subdirectory("${GGML_SOURCE_DIR}" ggml)

add_library(yyjson STATIC "${ACESTEP_SOURCE_DIR}/vendor/yyjson/yyjson.c")
set_target_properties(yyjson PROPERTIES POSITION_INDEPENDENT_CODE ON)
target_include_directories(yyjson PUBLIC "${ACESTEP_SOURCE_DIR}/vendor/yyjson")
if(MSVC)
    target_compile_options(yyjson PRIVATE /W0)
else()
    target_compile_options(yyjson PRIVATE -w)
endif()

add_library(acestep_local_core STATIC
    "${ACESTEP_SOURCE_DIR}/src/request.cpp"
    "${ACESTEP_SOURCE_DIR}/src/model-store.cpp"
    "${ACESTEP_SOURCE_DIR}/src/pipeline-lm.cpp"
    "${ACESTEP_SOURCE_DIR}/src/pipeline-synth.cpp"
    "${ACESTEP_SOURCE_DIR}/src/pipeline-synth-ops.cpp"
    "${ACESTEP_SOURCE_DIR}/src/pipeline-understand.cpp"
)
set_target_properties(acestep_local_core PROPERTIES POSITION_INDEPENDENT_CODE ON)
add_dependencies(acestep_local_core acestep_local_version)
target_include_directories(acestep_local_core PRIVATE
    "${ACESTEP_SOURCE_DIR}/src"
    "${ACESTEP_SOURCE_DIR}"
    "${CMAKE_CURRENT_BINARY_DIR}"
)
target_include_directories(acestep_local_core SYSTEM PRIVATE
    "${GGML_SOURCE_DIR}/include"
)
target_link_libraries(acestep_local_core PUBLIC yyjson ggml Threads::Threads)
if(TARGET ggml-base)
    target_link_libraries(acestep_local_core PUBLIC ggml-base)
endif()
if(MSVC)
    target_compile_options(acestep_local_core PRIVATE /EHsc /W4 /wd4100 /wd4505)
else()
    target_compile_options(acestep_local_core PRIVATE -Wno-unused-parameter -Wno-unused-function -Wno-sign-conversion)
endif()

if(ACESTEP_BUILD_ANDROID_JNI)
    set(TARGET_NAME acestep_jni)
    set(BRIDGE_SOURCES
        "${CMAKE_CURRENT_SOURCE_DIR}/acestep_bridge.cpp"
        "${CMAKE_CURRENT_SOURCE_DIR}/../../android/app/src/main/cpp/acestep_jni.cpp"
    )
else()
    set(TARGET_NAME acestep_local)
    set(BRIDGE_SOURCES
        "${CMAKE_CURRENT_SOURCE_DIR}/acestep_bridge.cpp"
    )
endif()

add_library(${TARGET_NAME} SHARED ${BRIDGE_SOURCES})
add_dependencies(${TARGET_NAME} acestep_local_core acestep_local_version)
target_compile_definitions(${TARGET_NAME} PRIVATE ACESTEP_LOCAL_EXPORTS)
target_include_directories(${TARGET_NAME} PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}"
    "${ACESTEP_SOURCE_DIR}/src"
    "${ACESTEP_SOURCE_DIR}"
    "${CMAKE_CURRENT_BINARY_DIR}"
)
target_include_directories(${TARGET_NAME} SYSTEM PRIVATE
    "${GGML_SOURCE_DIR}/include"
)
target_link_libraries(${TARGET_NAME} PRIVATE acestep_local_core yyjson ggml Threads::Threads)
if(TARGET ggml-base)
    target_link_libraries(${TARGET_NAME} PRIVATE ggml-base)
endif()
if(ANDROID)
    add_link_options(-Wl,-z,max-page-size=16384)
    target_link_libraries(${TARGET_NAME} PRIVATE log)
    set_target_properties(ggml ggml-base PROPERTIES VERSION "" SOVERSION "")
    foreach(be IN LISTS GGML_AVAILABLE_BACKENDS)
        if(TARGET ${be})
            set_target_properties(${be} PROPERTIES VERSION "" SOVERSION "")
        endif()
    endforeach()
elseif(UNIX AND NOT APPLE)
    target_link_libraries(${TARGET_NAME} PRIVATE m)
    set_target_properties(${TARGET_NAME} PROPERTIES
        BUILD_WITH_INSTALL_RPATH TRUE
        INSTALL_RPATH "$ORIGIN"
    )
    set_target_properties(ggml ggml-base PROPERTIES
        VERSION ""
        SOVERSION ""
        BUILD_WITH_INSTALL_RPATH TRUE
        INSTALL_RPATH "$ORIGIN"
    )
    foreach(be IN LISTS GGML_AVAILABLE_BACKENDS)
        if(TARGET ${be})
            set_target_properties(${be} PROPERTIES
                VERSION ""
                SOVERSION ""
                BUILD_WITH_INSTALL_RPATH TRUE
                INSTALL_RPATH "$ORIGIN"
            )
        endif()
    endforeach()
endif()
if(MSVC)
    target_compile_options(${TARGET_NAME} PRIVATE /EHsc /W4 /wd4100 /wd4505)
else()
    target_compile_options(${TARGET_NAME} PRIVATE -fvisibility=hidden -Wno-unused-parameter -Wno-unused-function)
    set_target_properties(${TARGET_NAME} PROPERTIES CXX_VISIBILITY_PRESET hidden VISIBILITY_INLINES_HIDDEN ON)
endif()
