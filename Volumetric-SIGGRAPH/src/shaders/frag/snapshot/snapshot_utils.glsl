// This file is for utilities used by the offline fragment shadaer

const uint CLOUD = 0u;
const uint RAYLEIGH = 1u;
const uint MIE = 2u;
const uint OZONE = 3u;
const uint GROUND = 4u;

vec3 sampleSun(out float pdf, inout uint rng) {
    float u_1 = rand(rng);
    float u_2 = rand(rng);
    float phi = 2.0 * PI * u_2;

    float cos_theta = mix(cos(SUN_ANGULAR_RADIUS), 1.0, u_1);
    float sin_theta = sqrt(max(0.0, 1.0 - cos_theta * cos_theta));

    vec3 t; vec3 b;
    basis(SUN_DIR, t, b);

    pdf = 1.0 / SUN_SOLID_ANGLE;

    return sin_theta * cos(phi) * t + sin_theta * sin(phi) * b + cos_theta * SUN_DIR;
}

vec3 sampleRayleigh(vec3 dir, inout uint rng) {
    float u1 = rand(rng);
    float u2 = rand(rng);

    float z = 4.0 * u1 - 2.0;
    float w = pow(z + sqrt(z * z + 1.0), 1.0 / 3.0);
    float cos_theta = clamp(w - 1.0 / w, -1.0, 1.0);

    float sin_theta = sqrt(max(0.0, 1.0 - cos_theta * cos_theta));
    float phi = 2.0 * PI * u2;

    vec3 t, b;
    basis(dir, t, b);
    return sin_theta * cos(phi) * t + sin_theta * sin(phi) * b + cos_theta * dir;
}

// cosine weighted
vec3 sampleLambertian(vec3 normal, inout uint rng) {
    float u_1 = rand(rng);
    float u_2 = rand(rng);

    float z = u_1 * 2.0 - 1.0;
    float theta = u_2 * 2.0 * PI;
    float r = sqrt(max(0.0, 1.0 - z * z));

    vec3 p = vec3(r * cos(theta), r * sin(theta), z) + normal;

    vec3 dir = (dot(p, p) < 1e-6) ? normal : normalize(p);

    return dir;
}

vec3 samplePhase(uint phase, vec3 dir, inout uint rng) {
    if (phase == CLOUD) {
        return sample_HG_phase(dir, HG_G, rng);
    }

    if (phase == RAYLEIGH) {
        return sampleRayleigh(dir, rng);
    }

    if (phase == MIE) { // we use HG for mie because no good sampling for cornette-shanks
        return sample_HG_phase(dir, MIE_G, rng);
    }

    return vec3(-1.0);
}

vec3 sampleBRDF(uint type, vec3 dir, vec3 normal, inout uint rng) {
    if (type == GROUND) {
        return sampleLambertian(normal, rng);
    }

    return vec3(-1.0);
}


float phasePDF(uint phase, float cos_t) {
    if (phase == CLOUD) {
        return HG_phase(HG_G, cos_t);
    }

    if (phase == RAYLEIGH) {
        return phaseRayleigh(cos_t);
    }

    if (phase == MIE) { // we use HG for mie because no good sampling for cornette-shanks
        return HG_phase(MIE_G, cos_t);
    }

    return -1.0;
}

float BRDF_PDF(uint type, float cos_n) {
    if (type == GROUND) {
        return max(cos_n, 1e-6) / PI;
    }

    return -1.0;
}