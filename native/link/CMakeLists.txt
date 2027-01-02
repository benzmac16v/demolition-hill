# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the Rust internet link as a static library: target dh_link.
find_program(DH_CARGO cargo HINTS "$ENV{CARGO_HOME}/bin" "$ENV{HOME}/.cargo/bin" NO_CMAKE_FIND_ROOT_PATH)
if(NOT DH_CARGO)
    message(FATAL_ERROR "cargo not found: run scripts/install-rust.sh")
endif()

if(WIN32)
    set(DH_RUST_TARGET x86_64-pc-windows-gnu)
    set(DH_LINK_SYSTEM_LIBS bcrypt advapi32 kernel32 ntdll userenv ws2_32 dbghelp)
elseif(APPLE)
    # Apple silicon only: an Intel Mac would need its own target here.
    set(DH_RUST_TARGET aarch64-apple-darwin)
    set(DH_LINK_SYSTEM_LIBS "-framework Security" "-framework SystemConfiguration" "-framework CoreFoundation")
    # The same oldest macOS as the C++ code, or the linker complains.
    set(DH_CARGO_ENV "${CMAKE_COMMAND}" -E env "MACOSX_DEPLOYMENT_TARGET=${CMAKE_OSX_DEPLOYMENT_TARGET}")
else()
    set(DH_RUST_TARGET x86_64-unknown-linux-gnu)
    set(DH_LINK_SYSTEM_LIBS util rt pthread m dl)
endif()

set(DH_LINK_LIBRARY "${CMAKE_CURRENT_BINARY_DIR}/${DH_RUST_TARGET}/release/libdemohill_link.a")
file(GLOB_RECURSE DH_LINK_SOURCES CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/src/*.rs")
# Always a release build: the encryption is far too slow without.
add_custom_command(
    OUTPUT "${DH_LINK_LIBRARY}"
    COMMAND ${DH_CARGO_ENV} "${DH_CARGO}" build --release --locked --quiet --lib
            --target ${DH_RUST_TARGET} --target-dir "${CMAKE_CURRENT_BINARY_DIR}"
    COMMAND "${CMAKE_COMMAND}" -E touch "${DH_LINK_LIBRARY}"
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
    DEPENDS ${DH_LINK_SOURCES} Cargo.toml Cargo.lock
    COMMENT "Building the internet link (Rust)"
    VERBATIM
)
add_custom_target(dh_link_build DEPENDS "${DH_LINK_LIBRARY}")

add_library(dh_link STATIC IMPORTED GLOBAL)
set_target_properties(dh_link PROPERTIES
    IMPORTED_LOCATION "${DH_LINK_LIBRARY}"
    INTERFACE_INCLUDE_DIRECTORIES "${CMAKE_CURRENT_SOURCE_DIR}/include"
    INTERFACE_LINK_LIBRARIES "${DH_LINK_SYSTEM_LIBS}"
)
add_dependencies(dh_link dh_link_build)
# Its C functions are for the extension only, not for the whole process.
# Apple's linker has no such option: native/extension lists what it exports.
if(NOT APPLE)
    target_link_options(dh_link INTERFACE "LINKER:--exclude-libs,libdemohill_link.a")
endif()

if(DH_BUILD_TESTS AND NOT CMAKE_CROSSCOMPILING)
    add_test(NAME link_tests
        COMMAND ${DH_CARGO_ENV} "${DH_CARGO}" test --release --locked --quiet --lib
                --target ${DH_RUST_TARGET} --target-dir "${CMAKE_CURRENT_BINARY_DIR}"
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}")
endif()
