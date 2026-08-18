cmake_minimum_required(VERSION 3.20)
project(snip LANGUAGES CXX OBJCXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

set(CMAKE_OBJCXX_STANDARD 20)
set(CMAKE_OBJCXX_STANDARD_REQUIRED ON)

find_library(LIB_COCOA Cocoa REQUIRED)
find_library(LIB_COREGRAPHICS CoreGraphics REQUIRED)
find_library(LIB_CARBON Carbon REQUIRED)
find_library(LIB_IMAGEIO ImageIO REQUIRED)
find_library(LIB_SCREENCAPTUREKIT ScreenCaptureKit REQUIRED)

add_executable(snip
  MACOSX_BUNDLE
  src/main.cc
)

target_compile_options(snip PRIVATE
  $<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc>
  -Wall
  -Wextra
)

target_link_libraries(snip PRIVATE
  ${LIB_COCOA}
  ${LIB_COREGRAPHICS}
  ${LIB_CARBON}
  ${LIB_IMAGEIO}
  ${LIB_SCREENCAPTUREKIT}
)

# set_target_properties(snip PROPERTIES
#   MACOSX_BUNDLE TRUE
  # MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/resources/Info.plist"
  # MACOSX_BUNDLE_BUNDLE_NAME "SnippingTool"
  # MACOSX_BUNDLE_GUI_IDENTIFIER "com.local.snippingtool"
  # MACOSX_BUNDLE_SHORT_VERSION_STRING "1.0.0"
  # MACOSX_BUNDLE_BUNDLE_VERSION "1"
# )