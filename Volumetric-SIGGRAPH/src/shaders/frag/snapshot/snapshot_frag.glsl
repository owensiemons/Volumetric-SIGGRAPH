#version 330 core

// This file is the fragment shader for offline rendering

layout(location = 0) out vec4 fragColor;

uniform vec2 iResolution;
uniform int frame;

uniform vec3 CAMERA_POS;
uniform vec3 CAMERA_DIR;
uniform vec3 CAMERA_UP;
uniform vec3 CAMERA_RIGHT;

#include "common.glsl" // has to be after uniforms
#include "snapshot_utils.glsl"

const float MU_BAR_CLOUD = MU_S + MU_A;
const vec3 MU_BAR_ATMOS = BETA_RAYLEIGH + MIE_EXTINCTION_SCALE * BETA_MIE + OZONE_ABSORPTION;

// For now we only render one RGB channel per instance
// makes things more simple and easier to start spectral rendering later
int rgb;

// density functions
float ozoneDensity(float h) { // chapman profile
    float t = (h - OZONE_CENTER) / OZONE_SCALE_HEIGHT;
    return exp(0.5 * (1 - t - exp(-t)));
}


void mu_cloud(vec3 p, out float mu_s, out float mu_a) {
    mu_s = 0.0; mu_a = 0.0;
    if (map(p) < 0.0) {
        mu_s = MU_S;
        mu_a = MU_A;
    }
}

void mu_rayleigh(vec3 p, float h, out float mu_s, out float mu_a) {
    mu_s = BETA_RAYLEIGH[rgb] * exp(-h / RAYLEIGH_SCALE_HEIGHT);
    mu_a = 0.0;
}

void mu_mie(vec3 p, float h, out float mu_s, out float mu_a) {
    mu_s = BETA_MIE[rgb] * exp(-h / MIE_SCALE_HEIGHT);
    mu_a = (MIE_EXTINCTION_SCALE - 1.0) * mu_s;
}

void mu_ozone(vec3 p, float h, out float mu_s, out float mu_a) {
    mu_s = 0.0;
    mu_a = OZONE_ABSORPTION[rgb] * ozoneDensity(h);
}

void mu_atmos(vec3 p, out float mu_s, out float mu_a) {
    float h = max(length(p - PLANET_CENTER) - PLANET_RADIUS, 0.0);

    float mu_s_rayleigh; float mu_a_rayleigh;
    mu_rayleigh(p, h, mu_s_rayleigh, mu_a_rayleigh);

    float mu_s_mie; float mu_a_mie;
    mu_mie(p, h, mu_s_mie, mu_a_mie);

    float mu_s_ozone; float mu_a_ozone;
    mu_ozone(p, h, mu_s_ozone, mu_a_ozone);

    mu_s = mu_s_rayleigh + mu_s_mie + mu_s_ozone;
    mu_a = mu_a_rayleigh + mu_a_mie + mu_a_ozone;
}

// ratio tracking / transmittance functions
float cloudTransmittance(vec3 x, vec3 y, inout uint rng) {
    vec3 d = y - x;
    float len = length(d);
    if (len < 1e-6) return 1.0;
    vec3 rd = d / len;

    float T = 1.0;
    float tau = 0.0;
    float tau_max = len;

    for (int i = 0; i < 4096; i++) {
        tau -= log(1.0 - max(rand(rng), 1e-7)) / MU_BAR_CLOUD;
        if (tau >= tau_max || T <= 0.0) break;
        
        float mu_s; float mu_a;
        mu_cloud(x + tau * rd, mu_s, mu_a);

        T *= 1.0 - ((mu_s + mu_a) / MU_BAR_CLOUD);
    }

    return T;
}

float atmosTransmittance(vec3 x, vec3 y, inout uint rng) {
    vec3 d = y - x;
    float len = length(d);
    if (len < 1e-6) return 1.0;
    vec3 rd = d / len;

    float T = 1.0;
    float tau = 0.0;
    float tau_max = len;

    for (int i = 0; i < 4096; i++) {
        tau -= log(1.0 - max(rand(rng), 1e-7)) / MU_BAR_ATMOS[rgb];
        if (tau >= tau_max || T <= 0.0) break;

        float mu_s; float mu_a;
        mu_atmos(x + tau * rd, mu_s, mu_a);
        
        T *= 1.0 - ((mu_s + mu_a) / MU_BAR_ATMOS[rgb]);
    }

    return T;

}

float sunTransmittance(vec3 x, vec3 sun_dir, inout uint rng) {
    float tG0, tG1;
    if (intersectSphere(x, sun_dir, PLANET_CENTER, PLANET_RADIUS, tG0, tG1) && tG0 > 0.0) {
        return 0.0;
    }

    float T_cloud = 1.0;
    float tC0, tC1;
    if (cloudInterval(x, sun_dir, tC0, tC1)) {
        vec3 entry = x + max(0.0, tC0) * sun_dir;
        vec3 exit = x + tC1 * sun_dir;
        T_cloud = cloudTransmittance(entry, exit, rng);
    }

    float T_atmos = 1.0;
    float tS0, tS1;
    if (intersectSphere(x, sun_dir, PLANET_CENTER, ATMOSPHERE_RADIUS, tS0, tS1)) {
        vec3 entry = x + max(0.0, tS0) * sun_dir;
        vec3 exit = x + tS1 * sun_dir;
        T_atmos = atmosTransmittance(entry, exit, rng);
    }
    
    return T_cloud * T_atmos;
}

// shade objects
float shadeSunDisk(float cosT) {
    if (cosT <= cos(SUN_ANGULAR_RADIUS)) {
        return 0.0;
    }

    float a = vec3(0.397, 0.503, 0.652)[rgb]; // coefficient for RGB wavelength (680, 550, 440)
    a *= SUN_DARKENING_MULT;
    cosT = clamp(cosT, -1.0, 1.0);
    float dist_center = acos(cosT) / SUN_ANGULAR_RADIUS;

    float mu = sqrt(max(0.0, 1.0 - dist_center * dist_center));

    float factor = pow(max(mu, 1e-6), a); 

    return SUN_RADIANCE[rgb] * SUN_COLOR[rgb] * factor;
}

float shadeGround(vec3 gP, vec3 n, vec3 sunDir, inout uint rng) {
    float NdotL = dot(n, sunDir);
    if (NdotL < 0.0) {
        return 0.0;
    }

    float sunAtt = sunTransmittance(gP, sunDir, rng);
    return GROUND_ALBEDO[rgb] * sunAtt * NdotL / PI;
}

// delta tracking functions
float free_flight_cloud(vec3 x, vec3 rd, float tMax, inout uint rng,
    out float ta, out float mu_s,
    out float mu_a, out bool collided) {

    float tau = 0.0;
    collided = false;

    float tb;
    if (!cloudInterval(x, rd, ta, tb)) return -1.0;

    if (ta < 0.0) ta = 0.0;
    if (tb > tMax) tb = tMax;

    float tau_max = tb - ta;

     for (int i = 0; i < 4096; i++) {
        tau -= log(max(1.0 - rand(rng), 1e-7)) / MU_BAR_CLOUD;
        if (tau >= tau_max) break;

        mu_cloud(x + (ta + tau) * rd, mu_s, mu_a);

        if (rand(rng) < (mu_s + mu_a) / MU_BAR_CLOUD) {
            collided = true;
            break;
        }
    }

    return tau;
}

float free_flight_atmos(vec3 x, vec3 rd, float tMax, 
    inout uint rng, out float ta, out float mu_s,
    out float mu_a, out bool collided, out uint type) {

    float tau = 0.0;
    collided = false;
    type = 0u;

    float tb;
    if (!intersectSphere(x, rd, PLANET_CENTER, ATMOSPHERE_RADIUS, ta, tb)) return -1.0;

    if (ta < 0.0) ta = 0.0;
    if (tb > tMax) tb = tMax;

    float tau_max = tb - ta;

    for (int i = 0; i < 4096; i++) {
        tau -= log(max(1.0 - rand(rng), 1e-7)) / MU_BAR_ATMOS[rgb];
        if (tau >= tau_max) break;

        float h = max(length(x + (ta + tau) * rd - PLANET_CENTER) - PLANET_RADIUS, 0.0);

        float mu_s_rayleigh; float mu_a_rayleigh;
        mu_rayleigh(x + (ta + tau) * rd, h, mu_s_rayleigh, mu_a_rayleigh);

        float mu_s_mie; float mu_a_mie;
        mu_mie(x + (ta + tau) * rd, h, mu_s_mie, mu_a_mie);

        float mu_s_ozone; float mu_a_ozone;
        mu_ozone(x + (ta + tau) * rd, h, mu_s_ozone, mu_a_ozone);

        mu_s = mu_s_rayleigh + mu_s_mie + mu_s_ozone;
        mu_a = mu_a_rayleigh + mu_a_mie + mu_a_ozone;


        if (rand(rng) < (mu_s + mu_a) / MU_BAR_ATMOS[rgb]) {
            collided = true;
            float p_rayleigh = mu_s_rayleigh / max(mu_s_rayleigh + mu_s_mie, 1e-6);

            if (rand(rng) < p_rayleigh) {
                type = RAYLEIGH;
            } else { // No ozone since it only absorbs and we can attenuate throughput later
                type = MIE;
            }
            break;
        }
    }

    return tau;
}

vec3 surfaceRadiance(inout float col, inout float throughput, inout vec3 x, vec3 rd, out float new_pdf, inout uint rng) {
    vec3 normal = normalize(x - PLANET_CENTER);

    x += 1e-2 * normal;

    vec3 new_rd = sampleBRDF(GROUND, rd, normal, rng);
    

    float sun_pdf;
    vec3 w_i = sampleSun(sun_pdf, rng);
    float brdf_pdf = BRDF_PDF(GROUND, dot(normal, w_i));

    float w_sun = sun_pdf * sun_pdf / (sun_pdf * sun_pdf + brdf_pdf * brdf_pdf);

    col += throughput * shadeGround(x, normal, SUN_DIR, rng) * shadeSunDisk(dot(w_i, w_i)) * w_sun / sun_pdf;
    throughput *= GROUND_ALBEDO[rgb];

    new_pdf = BRDF_PDF(GROUND, dot(normal, new_rd));
    return new_rd;

}

float radiance(vec3 x, vec3 rd, inout uint rng) {
    float col = 0.0;
    // since we cant do recursion in glsl,
    // throughput is the stand in where we
    // multiply in coefficients of L_ins
    float throughput = 1.0;

    float phase_pdf = 0.0;
    float sun_pdf = 1.0 / SUN_SOLID_ANGLE;
    bool hitPlanet = false;
    vec3 groundNormal = vec3(0.0);

    // We add in primary ray sun radiance here so it doesnt create noise
    // with the binary delta tracking collisions
    float s = shadeSunDisk(dot(rd, SUN_DIR));
    if (s > 0.0) {
        col += sunTransmittance(x, rd, rng) * s;
    }

    for (int depth = 0; depth < 512; depth++) {  

        // intersection tests
        float tS0; float tS1;
        if (!intersectSphere(x, rd, PLANET_CENTER, ATMOSPHERE_RADIUS, tS0, tS1)) {
            break;
        }

        float tMax = tS1;
        float tG0; float tG1;
        if (intersectSphere(x, rd, PLANET_CENTER, PLANET_RADIUS, tG0, tG1)) {
            tMax = min(tG0, tS1);
            hitPlanet = true;
        }

        // free flight sampling
        bool cloud_collided; bool atmos_collided;
        float cloud_ta; float atmos_ta;
        float mu_s_cloud; float mu_a_cloud;
        float mu_s_atmos; float mu_a_atmos;
        uint atmos_type;

        float tau_cloud = free_flight_cloud(x, rd, tMax, rng, cloud_ta, mu_s_cloud, mu_a_cloud, cloud_collided);
        float tau_atmos = free_flight_atmos(x, rd, tMax, rng, atmos_ta, mu_s_atmos, mu_a_atmos, atmos_collided, atmos_type);

        bool collided = cloud_collided || atmos_collided;

        float tau;
        uint winner_type;

        if (!atmos_collided || (cloud_collided && (cloud_ta + tau_cloud < atmos_ta + tau_atmos))) {
            winner_type = CLOUD;
            tau = cloud_ta + tau_cloud;
        } else {
            winner_type = atmos_type;
            tau = atmos_ta + tau_atmos;
        }
        
        if (!collided) {
            // no collision -> shade objects

            if (hitPlanet && tG0 > 1e-3) {
                vec3 gP = x + rd * tG0;

                float surface_pdf;
                rd = surfaceRadiance(col, throughput, gP, rd, surface_pdf, rng);
                x = gP;

                phase_pdf = surface_pdf;

                hitPlanet = false;
                continue;
            } else {
                if (depth == 0) break; // we already did primary ray sun shading

                // MIS with power heuristic
                float w_phase = phase_pdf * phase_pdf / (phase_pdf * phase_pdf + sun_pdf * sun_pdf);
                col += throughput * w_phase * shadeSunDisk(dot(rd, SUN_DIR));
                break;
            }

        }

        vec3 y = x + tau * rd; // interaction point

        float mu_s; float mu_a;

        if (winner_type == CLOUD) {
            mu_s = mu_s_cloud;
            mu_a = mu_a_cloud;
        } else {
            mu_s = mu_s_atmos;
            mu_a = mu_a_atmos;
        }

        throughput *= mu_s / max(mu_s + mu_a, 1e-6);

        // == Next Event Estimation ==
        vec3 w_i = sampleSun(sun_pdf, rng);
        phase_pdf = phasePDF(winner_type, dot(rd, w_i));

        float T_sun = sunTransmittance(y, w_i, rng);

        // MIS with power heuristic
        float w_sun = sun_pdf * sun_pdf / (sun_pdf * sun_pdf + phase_pdf * phase_pdf);
        col += clamp(throughput * shadeSunDisk(dot(w_i, SUN_DIR)) * T_sun * phase_pdf * w_sun / sun_pdf, 0.0, 2.0); // temp clamping

        // Russian roulette
        float p = clamp(throughput, 0.001, 1.0);
        if (depth > 3) {
            if (rand(rng) > p) break;
            throughput /= p;
        }

        hitPlanet = false;
        vec3 prev_rd = rd;
        rd = normalize(samplePhase(winner_type, rd, rng));
        phase_pdf = phasePDF(winner_type, dot(rd, prev_rd));
        x = y;
    }

    return col;
}

void main() {
    vec2 fragCoord = gl_FragCoord.xy;
    uvec2 uFragCoord = uvec2(fragCoord);
    uint rng = rngSeed(uFragCoord, uint(frame));

    rgb = (frame + int(pcg_hash(uFragCoord.y * uint(iResolution.x) + uFragCoord.x) % 3u)) % 3;

    fragCoord += vec2(rand(rng) - 0.5, rand(rng) - 0.5); // jitter
    vec3 ro = CAMERA_POS;
    vec3 rd = generateRay(fragCoord);


    float tAtmo0, tAtmo1, tGround0, tGround1;
    bool  hitGroundFlag;
    bool  hitAtmo = intersectScene(ro, rd,
                                   tAtmo0, tAtmo1,
                                   tGround0, tGround1,
                                   hitGroundFlag, rng);
    if (!hitAtmo) {
        // if we dont hit the atmosphere we also dont hit the ground
        fragColor = vec4(0.0, 0.0, 0.0, 1.0);
        fragColor[rgb] = 3.0 * shadeSunDisk(dot(rd, SUN_DIR));
        return;
    }

    vec3 color = vec3(0.0);
    color[rgb] = 3.0 * radiance(ro, rd, rng);

    fragColor = vec4(color, 1.0);
}


/* TODO:
spherical shells for MU_BAR_ATMOS
spectral rendering
better firefly reduction

HG-Draine


*/