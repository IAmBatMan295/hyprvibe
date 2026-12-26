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

find_package(Qt6 REQUIRED COMPONENTS Core Gui Qml DBus)
find_package(PkgConfig REQUIRED)
pkg_check_modules(PULSE REQUIRED IMPORTED_TARGET libpulse)

add_library(hyprvibe_core STATIC
  LauncherModel.hpp
  LauncherModel.cpp
  PulseEngine.hpp
  PulseEngine.cpp
  DBusEngine.hpp
  DBusEngine.cpp
  SystemCore.hpp
  SystemCore.cpp
)

target_link_libraries(hyprvibe_core PUBLIC
  Qt6::Core
  Qt6::Gui
  Qt6::Qml
  Qt6::DBus
  PkgConfig::PULSE
)

target_compile_options(hyprvibe_core PRIVATE -Wall -Wextra)
if(CMAKE_BUILD_TYPE STREQUAL "Release" AND NOT HYPRVIBE_SANITIZERS)
  target_compile_options(hyprvibe_core PRIVATE -O3 -fstack-protector-strong)
  target_compile_definitions(hyprvibe_core PRIVATE _FORTIFY_SOURCE=2)
endif()

if(HYPRVIBE_SANITIZERS)
  target_compile_options(hyprvibe_core PUBLIC -fsanitize=address,undefined -fno-omit-frame-pointer -O1 -g)
  target_link_options(hyprvibe_core PUBLIC -fsanitize=address,undefined)
endif()

qt_add_library(hyprvibelauncher SHARED
  Plugin.cpp
)

set_target_properties(hyprvibelauncher PROPERTIES
  PREFIX "lib"
  OUTPUT_NAME "hyprvibelauncher"
  LIBRARY_OUTPUT_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/../HyprVibeLauncher"
)

target_link_libraries(hyprvibelauncher PRIVATE hyprvibe_core)
target_compile_options(hyprvibelauncher PRIVATE -Wall -Wextra)
if(CMAKE_BUILD_TYPE STREQUAL "Release" AND NOT HYPRVIBE_SANITIZERS)
  target_link_options(hyprvibelauncher PRIVATE -Wl,-z,relro,-z,now -Wl,--strip-all)
endif()

add_executable(hyprvibe-dmenu hyprvibe-dmenu.cpp)
target_compile_options(hyprvibe-dmenu PRIVATE -Wall -Wextra)
if(CMAKE_BUILD_TYPE STREQUAL "Release" AND NOT HYPRVIBE_SANITIZERS)
  target_compile_options(hyprvibe-dmenu PRIVATE -O3 -fstack-protector-strong)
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
add_test(NAME hyprvibe-core-tests COMMAND hyprvibe-core-tests)
