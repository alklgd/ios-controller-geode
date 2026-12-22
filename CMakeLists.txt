cmake_minimum_required(VERSION 3.21)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)

project(IOSControllerSupport VERSION 1.0.0)

add_library(${PROJECT_NAME} SHARED src/main.mm)

if (APPLE)
	# Objective-C++ with ARC; GameController/Foundation are system frameworks
	set_source_files_properties(src/main.mm PROPERTIES
		COMPILE_FLAGS "-fobjc-arc"
	)
	target_link_libraries(${PROJECT_NAME} "-framework GameController" "-framework Foundation")
endif()

if (NOT DEFINED ENV{GEODE_SDK})
	message(FATAL_ERROR "Unable to find Geode SDK! Please define GEODE_SDK environment variable to point to Geode")
else()
	message(STATUS "Found Geode: $ENV{GEODE_SDK}")
endif()

add_subdirectory($ENV{GEODE_SDK} ${CMAKE_CURRENT_BINARY_DIR}/geode)

setup_geode_mod(${PROJECT_NAME})
