cmake_minimum_required(VERSION 3.21)
project(Volumetric-SIGGRAPH CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(glfw3 CONFIG REQUIRED)
find_package(glad CONFIG REQUIRED)
find_package(PNG REQUIRED)
find_package(GLM CONFIG REQUIRED)

set(SOURCES
    src/main.cpp
    src/shader_class.cpp
    src/camera_class.cpp
    src/common.cpp
    src/astronomy.cpp)

set(HEADERS
    src/shader_class.hpp
    src/camera_class.hpp
    src/common.hpp
    src/astronomy.hpp)

add_executable(Volumetric-SIGGRAPH ${SOURCES})
target_sources(Volumetric-SIGGRAPH PRIVATE ${HEADERS})

target_link_libraries(Volumetric-SIGGRAPH PRIVATE glfw glad::glad PNG::PNG glm::glm)
