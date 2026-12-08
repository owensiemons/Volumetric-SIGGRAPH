#pragma once
#include "common.hpp"
#include <regex>
#include <filesystem>
#include <functional>

class Shader {
public:
    Shader(const char* frag_path, const char* vert_path);

    void useProgram() {
        glUseProgram(_shader_program);
    }

    unsigned int getProgram() {
        return _shader_program;
    }
private:
    void init_shaders(unsigned int vert_shader, unsigned int frag_shader, const char* vert_src, const char* frag_src);
    std::string processIncludes(const std::string& input, const std::vector<std::string>& includeDirs);
    std::string findIncludeFile(const std::string& fileName, const std::vector<std::string>& includeDirs);
    std::string readFile(const std::string& fileName);
    unsigned int _shader_program;
};