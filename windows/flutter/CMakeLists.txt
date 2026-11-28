# This file controls Flutter-level build steps. It should not be edited.
cmake_minimum_required(VERSION 3.14)

set(EPHEMERAL_DIR "${CMAKE_CURRENT_SOURCE_DIR}/ephemeral")

# Configuration provided via flutter tool.
include(${EPHEMERAL_DIR}/generated_config.cmake)

# TODO: Move the rest of this into files in ephemeral/. This section
# will eventually be replaced by something that can use any of the CMake
# output files.
set(WRAPPER_ROOT "${EPHEMERAL_DIR}/cpp_client_wrapper")

# Set the default path for built libraries within the build directory.
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/flutter)

# === Flutter Library ===
# Specify the location of the Flutter Engine and the Flutter project.
set(FLUTTER_LIBRARY "${EPHEMERAL_DIR}/flutter_engine.dll")
set(FLUTTER_LIBRARY_HEADERS "${EPHEMERAL_DIR}/cpp_client_wrapper/include")
set(FLUTTER_LIBRARY_SOURCE "${EPHEMERAL_DIR}/cpp_client_wrapper")

# === Wrapper ===
# Include the Flutter library and the wrapper.
add_library(flutter STATIC
  ${FLUTTER_LIBRARY_SOURCE}/flutter_engine.cc
  ${FLUTTER_LIBRARY_SOURCE}/flutter_view_controller.cc
  ${FLUTTER_LIBRARY_SOURCE}/flutter_windows_engine.cc
  ${FLUTTER_LIBRARY_SOURCE}/flutter_windows_view.cc
  ${FLUTTER_LIBRARY_SOURCE}/plugin_registrant.cc
  ${FLUTTER_LIBRARY_SOURCE}/texture_registrar.cc
)
target_include_directories(flutter PUBLIC
  ${FLUTTER_LIBRARY_HEADERS}
)
target_link_libraries(flutter PUBLIC "${FLUTTER_LIBRARY}")

# === Flutter tool backend ===
# _flutter_additional_args is set by the Flutter tool.
add_custom_target(flutter_assemble
  COMMAND ${CMAKE_COMMAND} -E env
    ${FLUTTER_TOOL_ENVIRONMENT}
    "${FLUTTER_ROOT}/bin/flutter_tools.bat" assemble
    --output="${PROJECT_BINARY_DIR}/flutter"
    ${_flutter_additional_args}
  VERBATIM
)
