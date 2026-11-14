cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "label_bitmap_print_channel.cpp"
  "printer_driver_settings.cpp"
  "label_rtf_open_xml_channel.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})
target_compile_options(${BINARY_NAME} PRIVATE /WX)

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "prntvpt.lib" "ole32.lib" "oleaut32.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

set(LABEL_MANAGER_NATIVE_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../third_party/native")
set(LABEL_MANAGER_FREETYPE_SOURCE "${LABEL_MANAGER_NATIVE_ROOT}/freetype")
set(LABEL_MANAGER_FREETYPE_BUILD "${LABEL_MANAGER_NATIVE_ROOT}/build/freetype")
if(NOT EXISTS "${LABEL_MANAGER_FREETYPE_SOURCE}/include/ft2build.h")
  message(FATAL_ERROR "FreeType source is missing. Run tools/build_native_freetype.ps1 -SkipClone.")
endif()
target_include_directories(${BINARY_NAME} PRIVATE
  "${LABEL_MANAGER_FREETYPE_SOURCE}/include")
target_link_libraries(${BINARY_NAME} PRIVATE
  "$<$<CONFIG:Debug>:${LABEL_MANAGER_FREETYPE_BUILD}/Debug/freetyped.lib>"
  "$<$<NOT:$<CONFIG:Debug>>:${LABEL_MANAGER_FREETYPE_BUILD}/Release/freetype.lib>")

set(LABEL_MANAGER_NATIVE_DEFAULT_CONFIG "Release")
if(CMAKE_BUILD_TYPE STREQUAL "Debug")
  set(LABEL_MANAGER_NATIVE_DEFAULT_CONFIG "Debug")
endif()
set(LABEL_MANAGER_NATIVE_DEFAULT_XLSXWRITER_BUILD_DIR
  "${LABEL_MANAGER_NATIVE_ROOT}/build/libxlsxwriter")
if(LABEL_MANAGER_NATIVE_DEFAULT_CONFIG STREQUAL "Debug")
  set(LABEL_MANAGER_NATIVE_DEFAULT_XLSXWRITER_BUILD_DIR
    "${LABEL_MANAGER_NATIVE_ROOT}/build/libxlsxwriter_debug")
endif()
set(LABEL_MANAGER_NATIVE_DEFAULT_ZLIB_LIBRARY
  "${LABEL_MANAGER_NATIVE_ROOT}/build/zlib/${LABEL_MANAGER_NATIVE_DEFAULT_CONFIG}/libzs.lib")
if(LABEL_MANAGER_NATIVE_DEFAULT_CONFIG STREQUAL "Debug")
  set(LABEL_MANAGER_NATIVE_DEFAULT_ZLIB_LIBRARY
    "${LABEL_MANAGER_NATIVE_ROOT}/build/zlib/Debug/libzsd.lib")
endif()

set(LABEL_MANAGER_NATIVE_RTF_XLSX_ADAPTER "${CMAKE_CURRENT_SOURCE_DIR}/label_rtf_xlsx_native_adapter.cpp" CACHE FILEPATH
  "C++ adapter that implements WriteRtfOpenXmlWithNativeLibraries using rtf2html and libxlsxwriter")
set(LABEL_MANAGER_NATIVE_RTF2HTML_EXECUTABLE "${LABEL_MANAGER_NATIVE_ROOT}/build/rtf2html/Release/rtf2html.exe" CACHE FILEPATH
  "rtf2html executable built from the rtf2html open source project")
set(LABEL_MANAGER_NATIVE_XLSXWRITER_INCLUDE_DIR "${LABEL_MANAGER_NATIVE_ROOT}/libxlsxwriter/include" CACHE PATH
  "Optional include directory for libxlsxwriter")
set(LABEL_MANAGER_NATIVE_XLSXWRITER_LIBRARY "${LABEL_MANAGER_NATIVE_DEFAULT_XLSXWRITER_BUILD_DIR}/${LABEL_MANAGER_NATIVE_DEFAULT_CONFIG}/xlsxwriter.lib" CACHE FILEPATH
  "Optional libxlsxwriter library file")
set(LABEL_MANAGER_NATIVE_ZLIB_LIBRARY "${LABEL_MANAGER_NATIVE_DEFAULT_ZLIB_LIBRARY}" CACHE FILEPATH
  "Optional zlib library file used by libxlsxwriter")
if(NOT LABEL_MANAGER_NATIVE_RTF_XLSX_ADAPTER)
  set(LABEL_MANAGER_NATIVE_RTF_XLSX_ADAPTER "${CMAKE_CURRENT_SOURCE_DIR}/label_rtf_xlsx_native_adapter.cpp" CACHE FILEPATH
    "C++ adapter that implements WriteRtfOpenXmlWithNativeLibraries using rtf2html and libxlsxwriter" FORCE)
endif()
if(NOT LABEL_MANAGER_NATIVE_RTF2HTML_EXECUTABLE)
  set(LABEL_MANAGER_NATIVE_RTF2HTML_EXECUTABLE "${LABEL_MANAGER_NATIVE_ROOT}/build/rtf2html/Release/rtf2html.exe" CACHE FILEPATH
    "rtf2html executable built from the rtf2html open source project" FORCE)
endif()
if(NOT LABEL_MANAGER_NATIVE_XLSXWRITER_INCLUDE_DIR)
  set(LABEL_MANAGER_NATIVE_XLSXWRITER_INCLUDE_DIR "${LABEL_MANAGER_NATIVE_ROOT}/libxlsxwriter/include" CACHE PATH
    "Optional include directory for libxlsxwriter" FORCE)
endif()
if(NOT LABEL_MANAGER_NATIVE_XLSXWRITER_LIBRARY)
  set(LABEL_MANAGER_NATIVE_XLSXWRITER_LIBRARY "${LABEL_MANAGER_NATIVE_DEFAULT_XLSXWRITER_BUILD_DIR}/${LABEL_MANAGER_NATIVE_DEFAULT_CONFIG}/xlsxwriter.lib" CACHE FILEPATH
    "Optional libxlsxwriter library file" FORCE)
endif()
if(NOT LABEL_MANAGER_NATIVE_ZLIB_LIBRARY)
  set(LABEL_MANAGER_NATIVE_ZLIB_LIBRARY "${LABEL_MANAGER_NATIVE_DEFAULT_ZLIB_LIBRARY}" CACHE FILEPATH
    "Optional zlib library file used by libxlsxwriter" FORCE)
endif()

if(EXISTS "${LABEL_MANAGER_NATIVE_RTF_XLSX_ADAPTER}"
    AND EXISTS "${LABEL_MANAGER_NATIVE_RTF2HTML_EXECUTABLE}"
    AND EXISTS "${LABEL_MANAGER_NATIVE_XLSXWRITER_INCLUDE_DIR}"
    AND EXISTS "${LABEL_MANAGER_NATIVE_XLSXWRITER_LIBRARY}"
    AND EXISTS "${LABEL_MANAGER_NATIVE_ZLIB_LIBRARY}")
  set(LABEL_MANAGER_NATIVE_XLSXWRITER_LINK_LIBRARY "${LABEL_MANAGER_NATIVE_XLSXWRITER_LIBRARY}")
  set(LABEL_MANAGER_NATIVE_ZLIB_LINK_LIBRARY "${LABEL_MANAGER_NATIVE_ZLIB_LIBRARY}")
  set(LABEL_MANAGER_NATIVE_LOCAL_XLSXWRITER_DEBUG
    "${LABEL_MANAGER_NATIVE_ROOT}/build/libxlsxwriter_debug/Debug/xlsxwriter.lib")
  set(LABEL_MANAGER_NATIVE_LOCAL_XLSXWRITER_RELEASE
    "${LABEL_MANAGER_NATIVE_ROOT}/build/libxlsxwriter/Release/xlsxwriter.lib")
  set(LABEL_MANAGER_NATIVE_LOCAL_ZLIB_DEBUG
    "${LABEL_MANAGER_NATIVE_ROOT}/build/zlib/Debug/libzsd.lib")
  set(LABEL_MANAGER_NATIVE_LOCAL_ZLIB_RELEASE
    "${LABEL_MANAGER_NATIVE_ROOT}/build/zlib/Release/libzs.lib")
  if(EXISTS "${LABEL_MANAGER_NATIVE_LOCAL_XLSXWRITER_DEBUG}"
      AND EXISTS "${LABEL_MANAGER_NATIVE_LOCAL_XLSXWRITER_RELEASE}"
      AND EXISTS "${LABEL_MANAGER_NATIVE_LOCAL_ZLIB_DEBUG}"
      AND EXISTS "${LABEL_MANAGER_NATIVE_LOCAL_ZLIB_RELEASE}")
    set(LABEL_MANAGER_NATIVE_XLSXWRITER_LINK_LIBRARY
      "$<$<CONFIG:Debug>:${LABEL_MANAGER_NATIVE_LOCAL_XLSXWRITER_DEBUG}>$<$<NOT:$<CONFIG:Debug>>:${LABEL_MANAGER_NATIVE_LOCAL_XLSXWRITER_RELEASE}>")
    set(LABEL_MANAGER_NATIVE_ZLIB_LINK_LIBRARY
      "$<$<CONFIG:Debug>:${LABEL_MANAGER_NATIVE_LOCAL_ZLIB_DEBUG}>$<$<NOT:$<CONFIG:Debug>>:${LABEL_MANAGER_NATIVE_LOCAL_ZLIB_RELEASE}>")
  endif()
  string(REPLACE "\\" "/" LABEL_MANAGER_NATIVE_RTF2HTML_EXECUTABLE_LITERAL
    "${LABEL_MANAGER_NATIVE_RTF2HTML_EXECUTABLE}")
  target_sources(${BINARY_NAME} PRIVATE "${LABEL_MANAGER_NATIVE_RTF_XLSX_ADAPTER}")
  target_compile_definitions(${BINARY_NAME} PRIVATE "LABEL_MANAGER_HAS_NATIVE_RTF_XLSX=1")
  target_compile_definitions(${BINARY_NAME} PRIVATE
    "LABEL_MANAGER_NATIVE_RTF2HTML_EXECUTABLE=\"${LABEL_MANAGER_NATIVE_RTF2HTML_EXECUTABLE_LITERAL}\"")
  target_include_directories(${BINARY_NAME} PRIVATE "${LABEL_MANAGER_NATIVE_XLSXWRITER_INCLUDE_DIR}")
  target_link_libraries(${BINARY_NAME} PRIVATE
    "${LABEL_MANAGER_NATIVE_XLSXWRITER_LINK_LIBRARY}"
    "${LABEL_MANAGER_NATIVE_ZLIB_LINK_LIBRARY}")
endif()

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
