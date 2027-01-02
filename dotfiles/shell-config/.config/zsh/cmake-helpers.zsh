# CMake + Ninja (Cargo-style workflow; conventions in ~/Projects/AGENTS.md)
cnew() {
  local name="$1" mode="${2:-cpp}"
  if [[ -z "$name" || ( "$mode" != "c" && "$mode" != "cpp" && "$mode" != "single" ) ]]; then
    echo "Usage: cnew <name|.> [c|cpp|single]"
    return 1
  fi
  local target_name="${${name:A}:t}"
  target_name="${target_name//[^A-Za-z0-9._-]/_}"
  if [[ -z "$target_name" ]]; then
    echo "Error: Invalid project name '$name'."
    return 1
  fi
  mkdir -p "$name/src" || return 1

  if [[ ! -f "$name/CMakeLists.txt" ]]; then
    if [[ "$mode" == "c" ]]; then
      cat > "$name/CMakeLists.txt" <<EOF
cmake_minimum_required(VERSION 3.16)
project(${target_name} C)

set(CMAKE_C_STANDARD 17)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY \${CMAKE_BINARY_DIR})

file(GLOB_RECURSE SOURCES CONFIGURE_DEPENDS "\${CMAKE_SOURCE_DIR}/src/*.c")

add_executable(${target_name} \${SOURCES})
target_compile_options(${target_name} PRIVATE -Wall -Wextra -Wpedantic)
target_include_directories(${target_name} PRIVATE "\${CMAKE_SOURCE_DIR}/src")
EOF
    elif [[ "$mode" == "single" ]]; then
      cat > "$name/CMakeLists.txt" <<EOF
cmake_minimum_required(VERSION 3.16)
project(${target_name} CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY \${CMAKE_BINARY_DIR})

file(GLOB_RECURSE SOURCES CONFIGURE_DEPENDS "\${CMAKE_SOURCE_DIR}/src/*.cpp")

foreach(SRC IN LISTS SOURCES)
    get_filename_component(TARGET "\${SRC}" NAME_WE)
    add_executable(\${TARGET} "\${SRC}")
    target_compile_options(\${TARGET} PRIVATE -Wall -Wextra -Wpedantic)
    target_include_directories(\${TARGET} PRIVATE "\${CMAKE_SOURCE_DIR}/src")
endforeach()
EOF
    else
      cat > "$name/CMakeLists.txt" <<EOF
cmake_minimum_required(VERSION 3.16)
project(${target_name} CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY \${CMAKE_BINARY_DIR})

file(GLOB_RECURSE SOURCES CONFIGURE_DEPENDS "\${CMAKE_SOURCE_DIR}/src/*.cpp" "\${CMAKE_SOURCE_DIR}/src/*.hpp")

add_executable(${target_name} \${SOURCES})
target_compile_options(${target_name} PRIVATE -Wall -Wextra -Wpedantic)
target_include_directories(${target_name} PRIVATE "\${CMAKE_SOURCE_DIR}/src")
EOF
    fi
  fi

  local -a existing_src=("$name"/src/*(N))
  if (( ${#existing_src[@]} == 0 )); then
    if [[ "$mode" == "c" ]]; then
      printf '#include <stdio.h>\n\nint main(void) {\n    printf("Hello, world!\\n");\n    return 0;\n}\n' > "$name/src/main.c"
    elif [[ "$mode" == "single" ]]; then
      printf '#include <iostream>\n\nint main() {\n    std::cout << "Hello, world!\\n";\n    return 0;\n}\n' > "$name/src/example.cpp"
    else
      printf '#include <iostream>\n\nint main() {\n    std::cout << "Hello, world!\\n";\n    return 0;\n}\n' > "$name/src/main.cpp"
    fi
  fi

  if [[ ! -f "$name/.gitignore" ]]; then
    cat > "$name/.gitignore" <<'EOF'
build/
build-*/
out/
cmake-build-*/
CMakeCache.txt
CMakeFiles/
cmake_install.cmake
CTestTestfile.cmake
install_manifest.txt
compile_commands.json
build.ninja
.ninja_deps
.ninja_log
*.o
*.obj
*.a
*.so
*.so.*
*.dylib
*.exe
.cache/
.clangd/
.vscode/
.idea/
*.swp
*.swo
*~
.DS_Store
core
core.*
vgcore.*
*.log
EOF
  fi

  if (( $+commands[git] )) && [[ ! -d "$name/.git" ]]; then
    git -C "$name" init -b main >/dev/null
  fi
  echo "Initialized $name ($mode)"
}

cbuild() {
  if [[ ! -f CMakeLists.txt ]]; then
    echo "Error: No CMakeLists.txt in current directory."
    return 1
  fi
  local debug=0
  if [[ "${1:-}" == "-d" ]]; then
    debug=1
    shift
  fi
  if (( debug )); then
    if [[ ! -f build/build.ninja ]] || ! grep -q '^CMAKE_BUILD_TYPE:STRING=Debug$' build/CMakeCache.txt 2>/dev/null; then
      cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Debug -DCMAKE_EXPORT_COMPILE_COMMANDS=ON || return 1
    fi
  elif [[ ! -f build/build.ninja ]]; then
    cmake -S . -B build -G Ninja -DCMAKE_EXPORT_COMPILE_COMMANDS=ON || return 1
  elif grep -q '^CMAKE_BUILD_TYPE:STRING=Debug$' build/CMakeCache.txt 2>/dev/null; then
    cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE= -DCMAKE_EXPORT_COMPILE_COMMANDS=ON || return 1
  fi
  [[ -f build/compile_commands.json ]] && ln -sf build/compile_commands.json compile_commands.json
  cmake --build build "$@"
}

cclean() {
  rm -rf build compile_commands.json
}

crebuild() {
  cclean && cbuild "$@"
}

crun() {
  local -a bflags=()
  if [[ "${1:-}" == "-d" ]]; then
    bflags=(-d)
    shift
  fi
  local target="$1"
  if [[ -n "$target" ]]; then
    cbuild "${bflags[@]}" --target "$target" || return 1
    shift
    if [[ -x "build/$target" ]]; then
      "./build/$target" "$@"
      return
    fi
  else
    cbuild "${bflags[@]}" || return 1
  fi
  local -a bins=(build/*(N-.x))
  bins=(${bins:#*.so(|.*)})
  if (( $# == 0 && ${#bins[@]} == 1 )); then
    "./${bins[1]}"
  elif [[ -n "$target" ]]; then
    echo "Executable 'build/$target' not found. Available: ${bins[@]#build/}"
    return 1
  elif (( ${#bins[@]} == 0 )); then
    echo "No executables found in build/."
    return 1
  else
    echo "Multiple executables found. Usage: crun <target> [args...]"
    printf '  %s\n' "${bins[@]#build/}"
    return 1
  fi
}
