cmake_minimum_required(VERSION 3.20)
project(hyprvibe_launcher LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_VISIBILITY_INLINES_HIDDEN ON)

option(HYPRVIBE_SANITIZERS "Enable ASan + UBSan for test builds" OFF)
option(HYPRVIBE_ENABLE_LTO "Enable interprocedural optimization in Release builds" ON)

if(HYPRVIBE_ENABLE_LTO AND CMAKE_BUILD_TYPE STREQUAL "Release" AND NOT HYPRVIBE_SANITIZERS)
  include(CheckIPOSupported)
  check_ipo_supported(RESULT _ipo_ok OUTPUT _ipo_err)
  if(_ipo_ok)
    set(CMAKE_INTERPROCEDURAL_OPTIMIZATION ON)
  endif()
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Qml QmlModels DBus)
find_package(PkgConfig REQUIRED)
pkg_check_modules(PULSE REQUIRED IMPORTED_TARGET libpulse)
pkg_check_modules(FONTCONFIG REQUIRED IMPORTED_TARGET fontconfig)
pkg_check_modules(FREETYPE REQUIRED IMPORTED_TARGET freetype2)

add_library(hyprvibe_core STATIC
  LauncherModel.hpp
  LauncherModel.cpp
  PulseEngine.hpp
  PulseEngine.cpp
  DBusEngine.hpp
  DBusEngine.cpp
  TelemetryEngine.hpp
  TelemetryEngine.cpp
  FontCatalog.hpp
  FontCatalog.cpp
  AssetPreviewEngine.hpp
  AssetPreviewEngine.cpp
  ConfigCodec.hpp
  ConfigCodec.cpp
  SystemCore.hpp
  SystemCore.cpp
)

get_filename_component(HYPRVIBE_SOURCE_DEFAULTS_PATH
  "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../../templates/defaults.toml"
  ABSOLUTE
)
target_compile_definitions(hyprvibe_core PRIVATE
  HYPRVIBE_SOURCE_DEFAULTS_PATH="${HYPRVIBE_SOURCE_DEFAULTS_PATH}"
)

target_link_libraries(hyprvibe_core PUBLIC
  Qt6::Core
  Qt6::Gui
  Qt6::Qml
  Qt6::DBus
  PkgConfig::PULSE
  PkgConfig::FONTCONFIG
  PkgConfig::FREETYPE
)

target_compile_options(hyprvibe_core PRIVATE -Wall -Wextra)
if(CMAKE_BUILD_TYPE STREQUAL "Release" AND NOT HYPRVIBE_SANITIZERS)
  target_compile_options(hyprvibe_core PRIVATE -fstack-protector-strong)
  target_compile_definitions(hyprvibe_core PRIVATE _FORTIFY_SOURCE=2)
endif()

if(HYPRVIBE_SANITIZERS)
  target_compile_options(hyprvibe_core PUBLIC -fsanitize=address,undefined -fno-omit-frame-pointer -O1 -g)
  target_link_options(hyprvibe_core PUBLIC -fsanitize=address,undefined)
endif()

# Auto-generate hyprvibelauncher.qmltypes from hyprvibe_core MOC metatypes via Qt 6 qmltyperegistrar
# while preserving the single-SO Plugin.cpp + 2-symbol version-script architecture.
qt_extract_metatypes(hyprvibe_core OUTPUT_FILES HYPRVIBE_CORE_METATYPES)

set(_hyprvibe_foreign_metatypes)
foreach(_qt_target IN ITEMS Qt6::Core Qt6::Gui Qt6::Qml Qt6::QmlModels Qt6::DBus)
  get_target_property(_qt_iface_srcs ${_qt_target} INTERFACE_SOURCES)
  if(_qt_iface_srcs)
    foreach(_src IN LISTS _qt_iface_srcs)
      if(_src MATCHES "([^>:;]+metatypes\\.json)>$")
        list(APPEND _hyprvibe_foreign_metatypes "${CMAKE_MATCH_1}")
      elseif(_src MATCHES "metatypes\\.json$")
        list(APPEND _hyprvibe_foreign_metatypes "${_src}")
      endif()
    endforeach()
  endif()
endforeach()
list(REMOVE_DUPLICATES _hyprvibe_foreign_metatypes)
string(REPLACE ";" "," _hyprvibe_foreign_joined "${_hyprvibe_foreign_metatypes}")

set(HYPRVIBE_FOREIGN_TYPES_FILE "${CMAKE_CURRENT_BINARY_DIR}/hyprvibe_foreign_types.txt")
if(_hyprvibe_foreign_joined)
  file(GENERATE OUTPUT "${HYPRVIBE_FOREIGN_TYPES_FILE}"
    CONTENT "--foreign-types=${_hyprvibe_foreign_joined}\n"
  )
else()
  file(GENERATE OUTPUT "${HYPRVIBE_FOREIGN_TYPES_FILE}" CONTENT "\n")
endif()

set(HYPRVIBE_GENERATED_QMLTYPES "${CMAKE_CURRENT_BINARY_DIR}/hyprvibelauncher.qmltypes")
set(HYPRVIBE_TRACKED_QMLTYPES "${CMAKE_CURRENT_SOURCE_DIR}/../HyprVibeLauncher/hyprvibelauncher.qmltypes")
set(HYPRVIBE_TYPEREG_STUB_CPP "${CMAKE_CURRENT_BINARY_DIR}/hyprvibelauncher_qmltyperegistrations.cpp")

add_custom_command(
  OUTPUT "${HYPRVIBE_GENERATED_QMLTYPES}"
  BYPRODUCTS "${HYPRVIBE_TYPEREG_STUB_CPP}"
  DEPENDS
    "${HYPRVIBE_CORE_METATYPES}"
    "${HYPRVIBE_FOREIGN_TYPES_FILE}"
    Qt6::qmltyperegistrar
    ${_hyprvibe_foreign_metatypes}
  COMMAND $<TARGET_FILE:Qt6::qmltyperegistrar>
    --generate-qmltypes=${HYPRVIBE_GENERATED_QMLTYPES}
    --import-name=HyprVibeLauncher
    --major-version=1
    --minor-version=0
    "@${HYPRVIBE_FOREIGN_TYPES_FILE}"
    -o "${HYPRVIBE_TYPEREG_STUB_CPP}"
    "${HYPRVIBE_CORE_METATYPES}"
  COMMENT "Generating hyprvibelauncher.qmltypes via Qt6 qmltyperegistrar"
  VERBATIM
)
add_custom_target(hyprvibe_qmltypes DEPENDS "${HYPRVIBE_GENERATED_QMLTYPES}")
add_dependencies(hyprvibe_qmltypes hyprvibe_core)

qt_add_library(hyprvibelauncher SHARED
  Plugin.cpp
)

set_target_properties(hyprvibelauncher PROPERTIES
  PREFIX "lib"
  OUTPUT_NAME "hyprvibelauncher"
  LINK_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/hyprvibelauncher.ver"
)
if(CMAKE_BUILD_TYPE STREQUAL "Release" AND NOT HYPRVIBE_SANITIZERS AND NOT CMAKE_CXX_FLAGS MATCHES "-fsanitize=")
  set_target_properties(hyprvibelauncher PROPERTIES
    LIBRARY_OUTPUT_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/../HyprVibeLauncher"
  )
  add_custom_target(hyprvibe_qmltypes_sync
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
      "${HYPRVIBE_GENERATED_QMLTYPES}"
      "${HYPRVIBE_TRACKED_QMLTYPES}"
    DEPENDS hyprvibe_qmltypes
    COMMENT "Syncing hyprvibelauncher.qmltypes into Launcher/HyprVibeLauncher/"
  )
  add_dependencies(hyprvibelauncher hyprvibe_qmltypes_sync)
else()
  set_target_properties(hyprvibelauncher PROPERTIES
    LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}"
  )
  add_dependencies(hyprvibelauncher hyprvibe_qmltypes)
endif()

target_link_libraries(hyprvibelauncher PRIVATE hyprvibe_core)
target_compile_options(hyprvibelauncher PRIVATE -Wall -Wextra)
if(NOT HYPRVIBE_SANITIZERS)
  target_link_options(hyprvibelauncher PRIVATE
    -Wl,--as-needed
    "-Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/hyprvibelauncher.ver"
  )
endif()
if(CMAKE_BUILD_TYPE STREQUAL "Release" AND NOT HYPRVIBE_SANITIZERS)
  target_compile_options(hyprvibelauncher PRIVATE -fstack-protector-strong)
  target_compile_definitions(hyprvibelauncher PRIVATE _FORTIFY_SOURCE=2)
  target_link_options(hyprvibelauncher PRIVATE -Wl,-z,relro,-z,now -Wl,--strip-all)
endif()

add_executable(hyprvibe-dmenu hyprvibe-dmenu.cpp)
target_compile_options(hyprvibe-dmenu PRIVATE -Wall -Wextra)
if(NOT HYPRVIBE_SANITIZERS)
  target_link_options(hyprvibe-dmenu PRIVATE -Wl,--as-needed)
endif()
if(CMAKE_BUILD_TYPE STREQUAL "Release" AND NOT HYPRVIBE_SANITIZERS)
  target_compile_options(hyprvibe-dmenu PRIVATE -fstack-protector-strong)
  target_compile_definitions(hyprvibe-dmenu PRIVATE _FORTIFY_SOURCE=2)
  target_link_options(hyprvibe-dmenu PRIVATE -Wl,-z,relro,-z,now -Wl,--strip-all)
elseif(HYPRVIBE_SANITIZERS)
  target_compile_options(hyprvibe-dmenu PRIVATE -fsanitize=address,undefined -fno-omit-frame-pointer -O1 -g)
  target_link_options(hyprvibe-dmenu PRIVATE -fsanitize=address,undefined)
endif()

enable_testing()

add_executable(hyprvibe-core-tests CoreTests.cpp)
target_link_libraries(hyprvibe-core-tests PRIVATE hyprvibe_core)
target_compile_options(hyprvibe-core-tests PRIVATE -Wall -Wextra)
target_compile_definitions(hyprvibe-core-tests PRIVATE
  HYPRVIBE_GENERATED_QMLTYPES_PATH="${HYPRVIBE_GENERATED_QMLTYPES}"
  HYPRVIBE_TRACKED_QMLTYPES_PATH="${HYPRVIBE_TRACKED_QMLTYPES}"
)
add_dependencies(hyprvibe-core-tests hyprvibe_qmltypes)
add_test(NAME hyprvibe-core-tests COMMAND hyprvibe-core-tests)
