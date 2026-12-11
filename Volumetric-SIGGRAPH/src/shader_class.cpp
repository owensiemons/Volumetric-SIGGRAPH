#include "shader_class.hpp"
#include <unordered_set>

namespace {
    std::string processIncludesRecursive(
        const std::string& input,
        const std::vector<std::string>& includeDirs,
        std::unordered_set<std::string>& activeIncludes,
        int depth,
        const std::function<std::string(const std::string&, const std::vector<std::string>&)>& findFile,
        const std::function<std::string(const std::string&)>& readFile)
    {
        if (depth > 32) {
            std::cerr << "ERROR::SHADER::INCLUDE_DEPTH_EXCEEDED" << std::endl;
            return "";
        }

        static const std::regex includeRegex(R"(^\s*#include\s*["<]([^">]+)[">])");

        std::istringstream stream(input);
        std::ostringstream output;
        std::string line;
        int lineNum = 0;

        while (std::getline(stream, line)) {
            ++lineNum;
            std::smatch match;
            if (std::regex_search(line, match, includeRegex)) {
                std::string includeFile = match[1].str();
                try {
                    std::string filePath = findFile(includeFile, includeDirs);
                    std::string canonical = std::filesystem::weakly_canonical(filePath).string();

                    if (activeIncludes.count(canonical)) {
                        std::cerr << "ERROR::SHADER::CIRCULAR_INCLUDE: " << filePath << std::endl;
                        continue;
                    }

                    activeIncludes.insert(canonical);
                    std::string content = readFile(filePath);
                    output << "#line 1\n"
                        << processIncludesRecursive(content, includeDirs, activeIncludes, depth + 1, findFile, readFile)
                        << "\n#line " << (lineNum + 1) << "\n";
                    activeIncludes.erase(canonical);
                }
                catch (const std::exception& e) {
                    std::cerr << "ERROR::SHADER::INCLUDE_FAILED: " << e.what() << std::endl;
                }
            }
            else {
                output << line << "\n";
            }
        }

        return output.str();
    }
} // namespace

std::string Shader::readFile(const std::string& fileName) {
    std::ifstream file(fileName);
    if (!file.is_open()) {
        throw std::runtime_error("Could not open file: " + fileName);
    }

    std::stringstream buffer;
    buffer << file.rdbuf();
    return buffer.str();
}

std::string Shader::findIncludeFile(const std::string& fileName, const std::vector<std::string>& includeDirs) {
    if (std::filesystem::exists(fileName)) {
        return fileName;
    }

    for (const auto& dir : includeDirs) {
        std::filesystem::path filePath = std::filesystem::path(dir) / fileName;
        if (std::filesystem::exists(filePath)) {
            return filePath.string();
        }
    }

    throw std::runtime_error("File not found: " + fileName);
}

std::string Shader::processIncludes(const std::string& input, const std::vector<std::string>& includeDirs) {
    std::unordered_set<std::string> activeIncludes;
    return processIncludesRecursive(
        input,
        includeDirs,
        activeIncludes,
        0,
        [this](const std::string& f, const std::vector<std::string>& dirs) { return findIncludeFile(f, dirs); },
        [this](const std::string& f) { return readFile(f); }
    );
}

Shader::Shader(const char* frag_path, const char* vert_path) : _shader_program(0) {
    std::string vertexCode;
    std::string fragmentCode;

    try {
        vertexCode = readFile(vert_path);
        fragmentCode = readFile(frag_path);
    }
    catch (const std::exception& e) {
        std::cerr << "ERROR::SHADER::FILE_NOT_SUCCESSFULLY_READ: " << e.what() << std::endl;
        return;
    }

    std::vector<std::string> includeDirs = { "./src/shaders/frag", "./src/shaders/post", "./src/shaders", "./src/shaders/frag/realtime", "./src/shaders/frag/snapshot" };

    vertexCode = processIncludes(vertexCode, includeDirs);
    fragmentCode = processIncludes(fragmentCode, includeDirs);

    unsigned int vertexShader = glCreateShader(GL_VERTEX_SHADER);
    unsigned int fragmentShader = glCreateShader(GL_FRAGMENT_SHADER);
    _shader_program = glCreateProgram();

    init_shaders(vertexShader, fragmentShader, vertexCode.c_str(), fragmentCode.c_str());
}

void Shader::init_shaders(unsigned int vert_shader, unsigned int frag_shader, const char* vert_src, const char* frag_src) {
    auto logShaderError = [](unsigned int shader, const char* type) {
        int success = 0;
        glGetShaderiv(shader, GL_COMPILE_STATUS, &success);
        if (!success) {
            int logLen = 0;
            glGetShaderiv(shader, GL_INFO_LOG_LENGTH, &logLen);
            std::string infoLog(logLen, '\0');
            glGetShaderInfoLog(shader, logLen, NULL, infoLog.data());
            std::cerr << "ERROR::SHADER::" << type << "::COMPILATION_FAILED\n" << infoLog << std::endl;
        }
        };

    glShaderSource(vert_shader, 1, &vert_src, NULL);
    glCompileShader(vert_shader);
    logShaderError(vert_shader, "VERTEX");

    glShaderSource(frag_shader, 1, &frag_src, NULL);
    glCompileShader(frag_shader);
    logShaderError(frag_shader, "FRAGMENT");

    glAttachShader(_shader_program, vert_shader);
    glAttachShader(_shader_program, frag_shader);
    glLinkProgram(_shader_program);

    int success = 0;
    glGetProgramiv(_shader_program, GL_LINK_STATUS, &success);
    if (!success) {
        int logLen = 0;
        glGetProgramiv(_shader_program, GL_INFO_LOG_LENGTH, &logLen);
        std::string infoLog(logLen, '\0');
        glGetProgramInfoLog(_shader_program, logLen, NULL, infoLog.data());
        std::cerr << "ERROR::SHADER::PROGRAM::LINKING_FAILED\n" << infoLog << std::endl;
    }

    glDeleteShader(vert_shader);
    glDeleteShader(frag_shader);
}