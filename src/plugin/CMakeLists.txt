cmake_minimum_required(VERSION 3.20)
set(NAME "WGRCameraFix" CACHE STRING "")
set(VERSION 1.0.0 CACHE STRING "")

macro(set_from_environment VARIABLE)
	if(NOT DEFINED ${VARIABLE} AND DEFINED ENV{${VARIABLE}})
		set(${VARIABLE} $ENV{${VARIABLE}})
	endif()
endmacro()

set_from_environment(VCPKG_ROOT)

# This plugin targets Skyrim SE post-Anniversary Edition (1.6.x/1.7.x) only.
add_compile_definitions(SKYRIM_AE)
add_compile_definitions(SKYRIM_SUPPORT_AE)
set(CommonLibName "CommonLibSSE")
set(CommonLibPath "${CMAKE_CURRENT_SOURCE_DIR}/extern/CommonLibSSE")

if(DEFINED VCPKG_ROOT)
	set(CMAKE_TOOLCHAIN_FILE "${VCPKG_ROOT}/scripts/buildsystems/vcpkg.cmake" CACHE STRING "")
	set(VCPKG_TARGET_TRIPLET "x64-windows-static" CACHE STRING "")
else()
	message(WARNING "Variable VCPKG_ROOT is not set. Continuing without vcpkg.")
endif()

set(VCPKG_OVERLAY_PORTS "${CommonLibPath}/cmake/ports")

set(Boost_USE_STATIC_RUNTIME OFF CACHE BOOL "")
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>" CACHE STRING "")

project(
	${NAME}
	VERSION ${VERSION}
	LANGUAGES CXX
)

if(PROJECT_SOURCE_DIR STREQUAL PROJECT_BINARY_DIR)
	message(FATAL_ERROR "In-source builds not allowed. Use a separate build directory.")
endif()

set(CMAKE_INTERPROCEDURAL_OPTIMIZATION ON)
set(Boost_USE_STATIC_LIBS ON)

if(NOT EXISTS "${CommonLibPath}/include/RE/Skyrim.h")
	message(FATAL_ERROR "CommonLibSSE not found at ${CommonLibPath}. Run: git submodule update --init --recursive")
endif()

add_subdirectory(${CommonLibPath} ${CommonLibName})

# Sources live alongside this CMakeLists.txt
set(headers PCH.h)
set(sources Plugin.cpp)

add_library(
	${PROJECT_NAME}
	SHARED
	${headers}
	${sources}
)

target_compile_features(${PROJECT_NAME} PRIVATE cxx_std_23)
target_compile_definitions(${PROJECT_NAME} PRIVATE _UNICODE)

target_include_directories(
	${PROJECT_NAME}
	PRIVATE
	${CMAKE_CURRENT_SOURCE_DIR}
)

target_link_libraries(
	${PROJECT_NAME}
	PRIVATE
	${CommonLibName}::${CommonLibName}
)

target_precompile_headers(
	${PROJECT_NAME}
	PRIVATE
	PCH.h
)

if(MSVC)
	target_compile_options(
		${PROJECT_NAME}
		PRIVATE
		/utf-8
		/permissive-
		/Zc:preprocessor
		/sdl
	)
endif()

# Output DLL to repo-root dist/Data/SKSE/Plugins/
# DIST_DIR can be overridden at configure time (e.g. by Docker build).
if(NOT DEFINED DIST_DIR)
	set(DIST_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../dist")
endif()

add_custom_command(TARGET ${PROJECT_NAME} POST_BUILD
	COMMAND ${CMAKE_COMMAND} -E make_directory "${DIST_DIR}/Data/SKSE/Plugins"
	COMMAND ${CMAKE_COMMAND} -E copy $<TARGET_FILE:${PROJECT_NAME}> "${DIST_DIR}/Data/SKSE/Plugins/")
