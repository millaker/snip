cmake_minimum_required(VERSION 3.20)
project(
  snip
  VERSION 1.0.0
  LANGUAGES CXX OBJCXX
)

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
  OPTIONS
    "FMT_INSTALL OFF"
)

CPMAddPackage(
  NAME argparse
  GITHUB_REPOSITORY p-ranav/argparse
  GIT_TAG v3.1
  OPTIONS
    "ARGPARSE_INSTALL OFF"
)

find_library(LIB_COCOA Cocoa REQUIRED)
find_library(LIB_COREGRAPHICS CoreGraphics REQUIRED)
find_library(LIB_CARBON Carbon REQUIRED)
find_library(LIB_IMAGEIO ImageIO REQUIRED)
find_library(LIB_SCREENCAPTUREKIT ScreenCaptureKit REQUIRED)
find_library(LIB_UNIFORMTYPEIDENTIFIERS UniformTypeIdentifiers REQUIRED)
find_library(LIB_SERVICEMANAGEMENT ServiceManagement REQUIRED)

set(APP_RESOURCES
  "${CMAKE_CURRENT_SOURCE_DIR}/resources/AppIcon.icns"
  "${CMAKE_CURRENT_SOURCE_DIR}/resources/StatusBarIcon.png"
  "${CMAKE_CURRENT_SOURCE_DIR}/resources/StatusBarIcon@2x.png"
)
set_source_files_properties(
  ${APP_RESOURCES}
  PROPERTIES
    MACOSX_PACKAGE_LOCATION "Resources"
)

add_executable(
  snip
  MACOSX_BUNDLE
  src/main.mm
  src/screen_capture.mm
  src/snip_view.mm
  src/annotation_engine.mm
  src/pipeline.mm
  src/hotkey_manager.mm
  src/preferences.mm
  src/daemon.mm
  ${APP_RESOURCES}
)

set_target_properties(
  snip
  PROPERTIES
    MACOSX_BUNDLE TRUE
    MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/resources/Info.plist.in"
    MACOSX_BUNDLE_BUNDLE_NAME "Snip"
    MACOSX_BUNDLE_ICON_FILE "AppIcon.icns"
    MACOSX_BUNDLE_GUI_IDENTIFIER "com.millaker.snip"
    MACOSX_BUNDLE_SHORT_VERSION_STRING "${PROJECT_VERSION}"
    MACOSX_BUNDLE_BUNDLE_VERSION "${PROJECT_VERSION}"
)

target_compile_definitions(
  snip
  PRIVATE
    SNIP_VERSION="${PROJECT_VERSION}"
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
    ${LIB_SERVICEMANAGEMENT}
)

# Ad-hoc code signing post-build
find_program(CODESIGN_EXE codesign)
if(CODESIGN_EXE)
  add_custom_command(
    TARGET snip
    POST_BUILD
    COMMAND ${CODESIGN_EXE} --force --deep -s - "$<TARGET_BUNDLE_DIR:snip>"
    COMMENT "Ad-hoc code signing $<TARGET_BUNDLE_DIR:snip>"
  )
endif()

# Packaging
install(TARGETS snip BUNDLE DESTINATION .)
set(CPACK_GENERATOR "DragNDrop")
set(CPACK_PACKAGE_NAME "Snip")
set(CPACK_PACKAGE_VERSION "${PROJECT_VERSION}")
set(CPACK_PACKAGE_FILE_NAME "${CPACK_PACKAGE_NAME}-${PROJECT_VERSION}-macOS")
set(CPACK_DMG_VOLUME_NAME "Snip")
set(CPACK_PACKAGE_ICON "${CMAKE_CURRENT_SOURCE_DIR}/resources/AppIcon.icns")
include(CPack)
