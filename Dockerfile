# syntax=docker/dockerfile:1
#
# Builds WGRCameraFix on a Linux host (no Windows containers required).
#
# C++ plugin:  clang-cl-19 + xwin (MSVC sysroot) → WGRCameraFix.dll
# Papyrus:     russo-2025/papyrus-compiler (native Linux ELF) → *.pex
#
# Stages:
#   env   — toolchain only; slow but fully cacheable
#   build — source copy + compile; fast on source changes
#
# Usage:
#   docker build -t wgr-camera-fix .
#   docker run --rm -v "$(pwd)/dist:/repo/dist" wgr-camera-fix
#
# Warm the env cache only:
#   docker build --target env -t wgr-env .

# ════════════════════════════════════════════════════════════════════════════
# STAGE 1: env  — all toolchain setup, fully cacheable
# ════════════════════════════════════════════════════════════════════════════
FROM debian:bookworm-slim AS env

ARG LLVM_VERSION=19
ARG XWIN_VERSION=0.10.0
ARG PAPYRUS_COMPILER_VERSION=2026.03.15

ENV DEBIAN_FRONTEND=noninteractive
ENV XWIN_SYSROOT=/xwin-out
ENV VCPKG_ROOT=/vcpkg
ENV VCPKG_DISABLE_METRICS=1
ENV VCPKG_FORCE_SYSTEM_BINARIES=1

# ── System packages + LLVM (stable — rarely changes, keep this layer intact) ──
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        ca-certificates curl wget gnupg \
        git cmake ninja-build \
        gcc g++ \
        tar zip unzip \
        python3 pkg-config; \
    wget -qO- https://apt.llvm.org/llvm-snapshot.gpg.key \
        | tee /etc/apt/trusted.gpg.d/apt.llvm.org.asc; \
    echo "deb https://apt.llvm.org/bookworm/ llvm-toolchain-bookworm-${LLVM_VERSION} main" \
        > /etc/apt/sources.list.d/llvm.list; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        clang-${LLVM_VERSION} \
        clang-tools-${LLVM_VERSION} \
        lld-${LLVM_VERSION} \
        llvm-${LLVM_VERSION} \
        llvm-${LLVM_VERSION}-dev; \
    rm -rf /var/lib/apt/lists/*

# ── Unversioned tool symlinks (cheap — separate layer so editing this list
# never forces apt-get to re-run) ────────────────────────────────────────────
RUN set -eux; \
    ln -sf /usr/bin/clang-${LLVM_VERSION}      /usr/local/bin/clang; \
    ln -sf /usr/bin/clang-cl-${LLVM_VERSION}   /usr/local/bin/clang-cl; \
    ln -sf /usr/bin/lld-link-${LLVM_VERSION}   /usr/local/bin/lld-link; \
    ln -sf /usr/bin/llvm-rc-${LLVM_VERSION}    /usr/local/bin/llvm-rc; \
    ln -sf /usr/bin/llvm-mt-${LLVM_VERSION}    /usr/local/bin/llvm-mt; \
    ln -sf /usr/bin/llvm-ar-${LLVM_VERSION}    /usr/local/bin/llvm-lib; \
    clang-cl --version; \
    lld-link --version

# ── xwin: splat MSVC sysroot ─────────────────────────────────────────────────
# Verbatim from alandtse/CommonLibSSE-NG main_ci.yml build-linux-cross-compile job
# (https://github.com/alandtse/CommonLibSSE-NG/blob/ng/.github/workflows/main_ci.yml)
# — the exact command verified working in their CI. BOTH --use-winsysroot-style
# AND --preserve-ms-arch-notation are required; without either, nothing under
# /winsysroot resolves and lld-link fails to find kernel32.lib etc.
ARG XWIN_MANIFEST_VERSION=17
ARG XWIN_SDK_VERSION=10.0.26100
ARG XWIN_CRT_VERSION=14.44.17.14

RUN set -eux; \
    curl -fsSL --retry 3 --retry-all-errors -o /tmp/xwin.tar.gz \
        "https://github.com/Jake-Shadle/xwin/releases/download/${XWIN_VERSION}/xwin-${XWIN_VERSION}-x86_64-unknown-linux-musl.tar.gz"; \
    expected=$(curl -fsSL --retry 3 --retry-all-errors \
        "https://github.com/Jake-Shadle/xwin/releases/download/${XWIN_VERSION}/xwin-${XWIN_VERSION}-x86_64-unknown-linux-musl.tar.gz.sha256"); \
    echo "$expected  /tmp/xwin.tar.gz" | sha256sum -c -; \
    tar -xzf /tmp/xwin.tar.gz -C /tmp; \
    install -Dm755 "/tmp/xwin-${XWIN_VERSION}-x86_64-unknown-linux-musl/xwin" /usr/local/bin/xwin; \
    xwin --accept-license --cache-dir /tmp/xwin-cache \
        --manifest-version "${XWIN_MANIFEST_VERSION}" \
        --sdk-version "${XWIN_SDK_VERSION}" \
        --crt-version "${XWIN_CRT_VERSION}" \
        splat \
        --output ${XWIN_SYSROOT} \
        --include-debug-libs \
        --use-winsysroot-style \
        --preserve-ms-arch-notation; \
    find ${XWIN_SYSROOT} -iname "kernel32.lib"; \
    test -n "$(find ${XWIN_SYSROOT} -iname "kernel32.lib")" || { echo "FATAL: kernel32.lib not found in xwin sysroot after splat"; exit 1; }; \
    rm -rf /tmp/xwin-cache /tmp/xwin.tar.gz "/tmp/xwin-${XWIN_VERSION}-x86_64-unknown-linux-musl" /usr/local/bin/xwin

# lld-link is case-sensitive on Linux; xwin splats most Windows SDK/CRT libs
# lowercase (advapi32.lib, dbghelp.lib, ole32.lib, version.lib, ...) but some
# vcpkg ports reference them in Microsoft's documented Title-case
# (Advapi32.lib, Dbghelp.lib, ...) via target_link_libraries. On real Windows
# this is invisible (NTFS is case-insensitive); here it's a hard link failure
# ("could not open 'Advapi32.lib'"). Add a Title-case symlink alias for every
# all-lowercase .lib so either spelling resolves.
RUN set -eux; \
    find ${XWIN_SYSROOT} -iname "*.lib" | while IFS= read -r f; do \
        dir=$(dirname "$f"); base=$(basename "$f"); \
        first=$(printf '%s' "$base" | cut -c1); \
        firstUpper=$(printf '%s' "$first" | tr 'a-z' 'A-Z'); \
        [ "$first" = "$firstUpper" ] && continue; \
        titlecase="${firstUpper}${base#?}"; \
        [ -e "$dir/$titlecase" ] || ln -s "$base" "$dir/$titlecase"; \
    done

# ── vcpkg ────────────────────────────────────────────────────────────────────
RUN git clone https://github.com/microsoft/vcpkg.git ${VCPKG_ROOT} --depth 1 \
    && ${VCPKG_ROOT}/bootstrap-vcpkg.sh -disableMetrics

# ── CommonLibSSE (powerof3 fork) ─────────────────────────────────────────────
RUN git clone https://github.com/powerof3/CommonLibSSE.git \
      --depth 1 /commonlibsse

# ── papyrus-compiler (native Linux ELF) ─────────────────────────────────────
# The release tarball extracts to a directory papyrus-compiler/ containing the
# actual binary named "papyrus" (not "papyrus-compiler") — extract elsewhere
# and symlink the real binary to the expected command name.
RUN curl -fsSL \
      "https://github.com/russo-2025/papyrus-compiler/releases/download/${PAPYRUS_COMPILER_VERSION}/papyrus-compiler-ubuntu.tar.gz" \
      | tar -xz -C /opt \
    && ln -sf /opt/papyrus-compiler/papyrus /usr/local/bin/papyrus-compiler \
    && chmod +x /opt/papyrus-compiler/papyrus

# ── CMake toolchain: clang-cl cross-compile ───────────────────────────────────
# Verbatim from alandtse/CommonLibSSE-NG:ng/cmake/toolchain-linux-clangcl.cmake
# Uses find_program (not absolute paths) to respect versioned symlinks
COPY <<'EOF' /cmake/toolchain-linux-clangcl.cmake
set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_SYSTEM_PROCESSOR AMD64)

set(_clangcl_names clang-cl clang-cl-19 clang-cl-18 clang-cl-17)
set(_lldlink_names lld-link lld-link-19 lld-link-18 lld-link-17)
set(_llvmrc_names  llvm-rc  llvm-rc-19  llvm-rc-18  llvm-rc-17)
set(_llvmmt_names  llvm-mt  llvm-mt-19  llvm-mt-18  llvm-mt-17)

find_program(CMAKE_C_COMPILER   NAMES ${_clangcl_names} REQUIRED)
find_program(CMAKE_CXX_COMPILER NAMES ${_clangcl_names} REQUIRED)
find_program(CMAKE_LINKER       NAMES ${_lldlink_names} REQUIRED)
find_program(CMAKE_RC_COMPILER  NAMES ${_llvmrc_names})
find_program(CMAKE_MT           NAMES ${_llvmmt_names})

# llvm-ar dispatches to MS lib.exe-compatible archiving (COFF .lib, /OUT: /MACHINE:
# flags) only when invoked under the name "llvm-lib" — a plain llvm-ar invocation
# produces Unix ar archives instead, which the Windows-Clang CMake platform module
# cannot consume. Without this, CMAKE_AR resolves to CMAKE_AR-NOTFOUND and every
# static-library target fails to link.
set(_llvmlib_names llvm-lib llvm-lib-19 llvm-lib-18 llvm-lib-17)
find_program(CMAKE_AR NAMES ${_llvmlib_names} REQUIRED)

# With VCPKG_CHAINLOAD_TOOLCHAIN_FILE set, vcpkg sets VCPKG_PLATFORM_TOOLSET=
# external and skips translating the triplet's VCPKG_CRT_LINKAGE into
# CMAKE_MSVC_RUNTIME_LIBRARY itself — it assumes the chainloaded toolchain owns
# that decision. This toolchain is chainloaded for every vcpkg port build (fmt,
# spdlog, commonlib-shared) as well as our own CMake invocation, so it's the one
# place that reliably applies static CRT (/MT, /MTd) everywhere. Without this,
# vcpkg packages default to Clang's normal dynamic-CRT behavior while our own
# targets (set via CMakeLists.txt's own CACHE var, which only reaches targets
# in *our* configure tree) end up static — causing lld-link's
# "/failifmismatch: mismatch detected for 'RuntimeLibrary'" at final link.
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>" CACHE STRING "" FORCE)

# When CMAKE_SYSTEM_NAME differs from the host (cross-compile), CMake does not
# reliably auto-detect the Ninja generator's make program from PATH. Set it
# explicitly so this propagates through every chainloaded vcpkg port build too.
if(NOT CMAKE_MAKE_PROGRAM)
    find_program(CMAKE_MAKE_PROGRAM NAMES ninja REQUIRED)
endif()

if(DEFINED XWIN_SYSROOT)
    set(_xwin_sysroot "${XWIN_SYSROOT}")
elseif(DEFINED ENV{XWIN_SYSROOT})
    set(_xwin_sysroot "$ENV{XWIN_SYSROOT}")
else()
    set(_xwin_sysroot "$ENV{HOME}/xwin-out")
endif()

# clang-cl uses /winsysroot<path> (no colon, concatenated)
# lld-link uses /winsysroot:<path> (with colon)
set(_xwin_compile_flags "--target=x86_64-pc-windows-msvc /winsysroot${_xwin_sysroot}")

if(NOT CMAKE_CXX_FLAGS MATCHES "winsysroot")
    set(CMAKE_C_FLAGS             "${CMAKE_C_FLAGS} ${_xwin_compile_flags}"          CACHE STRING "" FORCE)
    set(CMAKE_CXX_FLAGS           "${CMAKE_CXX_FLAGS} ${_xwin_compile_flags} /EHsc"  CACHE STRING "" FORCE)
    set(CMAKE_EXE_LINKER_FLAGS    "${CMAKE_EXE_LINKER_FLAGS} /winsysroot:${_xwin_sysroot}"    CACHE STRING "" FORCE)
    set(CMAKE_SHARED_LINKER_FLAGS "${CMAKE_SHARED_LINKER_FLAGS} /winsysroot:${_xwin_sysroot}" CACHE STRING "" FORCE)
endif()
if(NOT CMAKE_RC_FLAGS MATCHES "winsysroot")
    set(CMAKE_RC_FLAGS "${CMAKE_RC_FLAGS} ${_xwin_compile_flags}" CACHE STRING "" FORCE)
endif()
EOF

# ── vcpkg triplet: x64-windows-clangcl ───────────────────────────────────────
# Verbatim from alandtse/CommonLibSSE-NG:ng/examples/linux-cross-compile/custom-triplets/
# except VCPKG_CRT_LINKAGE: the plugin's CMakeLists.txt deliberately builds itself
# and the CommonLibSSE submodule with static CRT (CMAKE_MSVC_RUNTIME_LIBRARY=
# MultiThreaded, i.e. /MT) to avoid requiring the MSVC redistributable on end-user
# Skyrim installs. That cache var only affects targets built by our own CMake
# invocation, NOT vcpkg's internally-driven package builds, so the triplet must
# independently match with static CRT or every vcpkg lib mismatches at link time
# (see: "/failifmismatch: mismatch detected for 'RuntimeLibrary'").
COPY <<'EOF' /cmake/triplets/x64-windows-clangcl.cmake
set(VCPKG_TARGET_ARCHITECTURE x64)
set(VCPKG_CRT_LINKAGE static)
set(VCPKG_LIBRARY_LINKAGE static)
set(VCPKG_CHAINLOAD_TOOLCHAIN_FILE /cmake/toolchain-linux-clangcl.cmake)
EOF

# ════════════════════════════════════════════════════════════════════════════
# STAGE 2: build  — source copy + compile
# ════════════════════════════════════════════════════════════════════════════
FROM env AS build

WORKDIR /repo
COPY . .

# CommonLibSSE lives outside the repo; symlink into the extern path CMakeLists expects
RUN mkdir -p src/plugin/extern \
 && ln -s /commonlibsse src/plugin/extern/CommonLibSSE

# Uncached diagnostic: verify the xwin sysroot actually has kernel32.lib where
# lld-link's /winsysroot auto-search expects it, BEFORE attempting configure.
# This runs fresh every build (not cached with the env stage) so we always see it.
RUN set -eux; \
    echo "=== xwin sysroot top-level ==="; \
    ls -la ${XWIN_SYSROOT}; \
    echo "=== xwin sysroot full tree (dirs only) ==="; \
    find ${XWIN_SYSROOT} -type d | sort; \
    echo "=== kernel32.lib search ==="; \
    find ${XWIN_SYSROOT} -iname "kernel32.lib" || echo "NOT FOUND ANYWHERE IN SYSROOT"

# ── C++ plugin ───────────────────────────────────────────────────────────────
RUN cmake -B src/plugin/build -S src/plugin \
      -G Ninja \
      -DCMAKE_MAKE_PROGRAM=/usr/bin/ninja \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_TOOLCHAIN_FILE=${VCPKG_ROOT}/scripts/buildsystems/vcpkg.cmake \
      -DVCPKG_CHAINLOAD_TOOLCHAIN_FILE=/cmake/toolchain-linux-clangcl.cmake \
      -DVCPKG_TARGET_TRIPLET=x64-windows-clangcl \
      -DVCPKG_HOST_TRIPLET=x64-linux \
      -DVCPKG_OVERLAY_TRIPLETS=/cmake/triplets \
      -DXWIN_SYSROOT=${XWIN_SYSROOT} \
      -DDIST_DIR=/repo/dist \
      || { \
           echo "##### fmt rel out.log #####"; \
           cat /vcpkg/buildtrees/fmt/config-x64-windows-clangcl-out.log 2>/dev/null; \
           echo "##### fmt rel ninja -v output (from CMakeCache dir) #####"; \
           find /vcpkg/buildtrees/fmt -maxdepth 1 -name "*.log" -exec sh -c 'echo "--- {} ---"; cat "{}"' \; 2>/dev/null; \
           exit 1; \
         } \
 && cmake --build src/plugin/build --config Release

# ── Papyrus scripts ───────────────────────────────────────────────────────────
# russo-2025/papyrus-compiler's actual CLI is "papyrus compile -i <in> -o <out>
# -h <headers-dir>" — no --game/--flags concept at all (verified via its own
# "papyrus help" output; the tool doesn't take a Flags.flg). -h is exactly our
# imports dir: "the directory with .psc header/import files that will be
# analyzed by the compiler but not compiled."
# -nocache: the compiler maintains a persistent .papyrus/ cache keyed to CWD,
# independent of -o. Confirmed locally: on a cache hit it silently skips
# *writing* a file's .pex even into a brand-new empty output dir, so a fresh
# invocation that happens to share a cache with a prior one can produce an
# incomplete dist/Data/Scripts/. Forcing -nocache makes every build
# deterministic regardless of any leftover cache state.
RUN mkdir -p dist/Data/Scripts dist/Data/Source/Scripts \
 && papyrus-compiler compile -nocache \
      -i src/papyrus/scripts \
      -o dist/Data/Scripts \
      -h src/papyrus/imports

# ── Assemble dist/ ────────────────────────────────────────────────────────────
RUN cp esp/*.esp dist/Data/ \
 && cp src/papyrus/scripts/*.psc dist/Data/Source/Scripts/

# ── Zip ───────────────────────────────────────────────────────────────────────
RUN cd dist \
 && zip -r "Werewolf Growth Reborn - Auto Camera and Uncapped Scale.zip" Data/ \
 && echo "=== dist/ ===" \
 && find . -type f | sort

CMD ["bash", "-c", "echo 'Build complete. Artifacts in /repo/dist/'"]

# ════════════════════════════════════════════════════════════════════════════
# STAGE 3: artifacts — scratch export target, contains ONLY dist/
# Build with: docker build --target artifacts --output type=local,dest=./dist .
# This writes dist/'s contents straight to ./dist on the host — no image is
# produced, no `docker create`/`docker cp` dance needed.
# ════════════════════════════════════════════════════════════════════════════
FROM scratch AS artifacts
COPY --from=build /repo/dist /
