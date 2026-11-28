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
    src/common.cpp)

set(HEADERS
    src/shader_class.hpp
    src/camera_class.hpp
    src/common.hpp)

add_executable(Volumetric-SIGGRAPH ${SOURCES})
target_sources(Volumetric-SIGGRAPH PRIVATE ${HEADERS})

target_link_libraries(Volumetric-SIGGRAPH PRIVATE glfw glad::glad PNG::PNG glm::glm)

# Copy shaders next to the binary on every build, so shader-only edits are picked up.
set(SHADER_FILES
    ${CMAKE_CURRENT_SOURCE_DIR}/src/shaders/vert.glsl
    ${CMAKE_CURRENT_SOURCE_DIR}/src/shaders/frag.glsl
    ${CMAKE_CURRENT_SOURCE_DIR}/src/shaders/final_post.glsl)

add_custom_target(copy_shaders ALL
    COMMAND ${CMAKE_COMMAND} -E make_directory
        $<TARGET_FILE_DIR:Volumetric-SIGGRAPH>/src/shaders
    COMMAND ${CMAKE_COMMAND} -E copy_if_different ${SHADER_FILES}
        $<TARGET_FILE_DIR:Volumetric-SIGGRAPH>/src/shaders
    DEPENDS ${SHADER_FILES})
add_dependencies(Volumetric-SIGGRAPH copy_shaders)

