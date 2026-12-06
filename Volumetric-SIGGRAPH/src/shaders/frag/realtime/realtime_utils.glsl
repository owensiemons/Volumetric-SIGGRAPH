// This file is for utilities used by the realtime fragment shadaer

vec3 tonemap(vec3 color) {
    vec3 m = color * EXPOSURE;
    m = 1.0 - exp(-max(m, vec3(0.0)));
    return pow(clamp(m, 0.0, 1.0), vec3(1.0 / 2.2));
}