cmake_minimum_required(VERSION 3.22.1)
project(convo_whisper C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_C_STANDARD 11)
# Fetched by tool/get_models.mjs.
set(W ${CMAKE_CURRENT_SOURCE_DIR}/../../../../../.cache/whisper.cpp)
if(NOT EXISTS ${W}/src/whisper.cpp)
  message(FATAL_ERROR "whisper.cpp is missing. Run: node tool/get_models.mjs")
endif()

set(GGML_VERSION 0)
set(GGML_BUILD_COMMIT 0)
configure_file(${W}/ggml/src/ggml-version.h.in ${CMAKE_CURRENT_BINARY_DIR}/ggml-version.h)

set(G ${W}/ggml/src)
set(SOURCES
  convo_whisper.cpp ${W}/src/whisper.cpp ${W}/src/aneforge/whisper-aneforge.cpp
  ${G}/ggml.c ${G}/ggml.cpp ${G}/ggml-alloc.c ${G}/ggml-backend.cpp ${G}/ggml-backend-meta.cpp ${G}/ggml-backend-reg.cpp
  ${G}/ggml-backend-dl.cpp ${G}/ggml-opt.cpp ${G}/ggml-quants.c ${G}/ggml-threading.cpp ${G}/gguf.cpp)
file(GLOB CPU ${G}/ggml-cpu/*.c ${G}/ggml-cpu/*.cpp ${G}/ggml-cpu/tiled/*.c ${G}/ggml-cpu/tiled/*.cpp)
list(APPEND SOURCES ${CPU})
if(CMAKE_SYSTEM_PROCESSOR MATCHES "aarch64|arm")
  list(APPEND SOURCES ${G}/ggml-cpu/arch/arm/quants.c ${G}/ggml-cpu/arch/arm/repack.cpp)
else()
  list(APPEND SOURCES ${G}/ggml-cpu/arch/x86/quants.c ${G}/ggml-cpu/arch/x86/repack.cpp
    ${G}/ggml-cpu/amx/amx.cpp ${G}/ggml-cpu/amx/mmq.cpp)
endif()

function(build name)
  add_library(${name} SHARED ${SOURCES})
  target_include_directories(${name} PRIVATE ${CMAKE_CURRENT_BINARY_DIR} ${W}/include ${W}/src ${W}/ggml/include ${G} ${G}/ggml-cpu)
  target_compile_definitions(${name} PRIVATE GGML_USE_CPU GGML_USE_CPU_REPACK _GNU_SOURCE NDEBUG
    WHISPER_VERSION="1.9.6")
  # Always optimised: a debug build would take minutes for each sentence.
  target_compile_options(${name} PRIVATE -O3 -w -fvisibility=hidden -ffunction-sections -fdata-sections ${ARGN})
  if(WIN32)  # Only for tool/bench/app_pipeline.dart.
    set_target_properties(${name} PROPERTIES PREFIX "")
  endif()
  if(ANDROID)
    target_link_libraries(${name} log)
    target_link_options(${name} PRIVATE -Wl,--gc-sections -Wl,-z,max-page-size=16384)
  endif()
endfunction()

if(ANDROID AND ANDROID_ABI STREQUAL "arm64-v8a")
  build(convo_whisper)
  # Phones since about 2018. Much faster, but older ones would crash on it.
  build(convo_whisper_fast -march=armv8.2-a+dotprod+fp16)
elseif(ANDROID AND ANDROID_ABI STREQUAL "armeabi-v7a")
  build(convo_whisper -mfpu=neon-vfpv4)
else()
  build(convo_whisper -mavx2 -mfma -mf16c -mbmi2)
endif()
