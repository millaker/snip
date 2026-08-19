cmake_minimum_required(VERSION 3.20)
project(snip LANGUAGES CXX OBJCXX)

if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE
    Debug
    CACHE STRING "Choose the type of build." FORCE
  )
endif()

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_OBJCXX_STANDARD 20)
set(CMAKE_OBJCXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

include(cmake/CPM.cmake)

CPMAddPackage(
  NAME fmt
  GITHUB_REPOSITORY fmtlib/fmt
  GIT_TAG 11.1.4
)

CPMAddPackage(
  NAME argparse
  GITHUB_REPOSITORY p-ranav/argparse
  GIT_TAG v3.1
)

find_library(LIB_COCOA Cocoa REQUIRED)
find_library(LIB_COREGRAPHICS CoreGraphics REQUIRED)
find_library(LIB_CARBON Carbon REQUIRED)
find_library(LIB_IMAGEIO ImageIO REQUIRED)
find_library(LIB_SCREENCAPTUREKIT ScreenCaptureKit REQUIRED)
find_library(LIB_UNIFORMTYPEIDENTIFIERS UniformTypeIdentifiers REQUIRED)

add_executable(
  snip
  src/main.cc
  src/screen_capture.mm
  src/snip_view.mm
  src/annotation_engine.mm
  src/pipeline.mm
  src/hotkey_manager.mm
  src/preferences.mm
  src/daemon.mm
)

target_compile_options(
  snip
  PRIVATE
    $<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc>
    -Wall
    -Wextra
    -g3
)

target_link_libraries(
  snip
  PRIVATE
    fmt::fmt
    argparse::argparse
    ${LIB_COCOA}
    ${LIB_COREGRAPHICS}
    ${LIB_CARBON}
    ${LIB_IMAGEIO}
    ${LIB_SCREENCAPTUREKIT}
    ${LIB_UNIFORMTYPEIDENTIFIERS}
)
