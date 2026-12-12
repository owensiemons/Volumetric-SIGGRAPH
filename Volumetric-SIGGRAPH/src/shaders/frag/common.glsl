#define PI 3.14159265359

// This file is for constants and functions used in both realtime and offline shaders

layout (std140) uniform CamData {
    vec3 CAMERA_POS;
    float pada;
    vec3 CAMERA_DIR;
    float padb;
    vec3 CAMERA_UP;
    float padc;
    vec3 CAMERA_RIGHT;
    float padd;
};

//Camera Parameters
const float TAN_HALF_FOV         = 0.57735026918962576; // tan(30°), half of the fov

//Post Process
const float EXPOSURE              = 2.3;

//Solar Parameters
const vec3  SUN_DIR              = normalize(vec3(0.290204, 0.5, -0.955741));
const vec3  SUN_COLOR            = vec3(1.0, 1.0, 1.0);
const vec3  SUN_INTENSITY        = vec3(12.0);   // irradiance
const float SUN_ANGULAR_RADIUS   = 0.01465;      // angular radius of the disk
const float SUN_SOLID_ANGLE      = 2.0 * PI * (1.0 - cos(SUN_ANGULAR_RADIUS));
const vec3  SUN_RADIANCE         = SUN_INTENSITY / SUN_SOLID_ANGLE; // radiance seen by camera
const float SUN_DARKENING_MULT   = 3.0; // cosmetic enhancement, can scale up

//World Parameters
const float PLANET_RADIUS        = 6375.0;
const float ATMOSPHERE_RADIUS    = 6560.0;
const float ATMOS_HEIGHT         = ATMOSPHERE_RADIUS - PLANET_RADIUS;
const vec3  PLANET_CENTER        = vec3(0.0, -(PLANET_RADIUS + 0.1), 0.0);

//Cloud Parameters
const float HG_G = 0.90;
const float MU_S = 15.0;
const float MU_A = 1.001;// .001 is closer to a real cloud
const vec3  CLOUD_CENTER = vec3(0.0, 3.0, -10.0); 
const float CLOUD_RADIUS = 2.5;

//Atmosphere Parameters (km-1)
const vec3  BETA_RAYLEIGH         = vec3(5.8e-3, 1.35e-2, 3.31e-2);
const float RAYLEIGH_SCALE_HEIGHT = 8.0;
const vec3  BETA_MIE              = vec3(4.0e-3, 4.0e-3, 4.0e-3);
const float MIE_SCALE_HEIGHT      = 1.2;
const float MIE_G                 = 0.758;
const float MIE_EXTINCTION_SCALE  = 1.11;
const vec3  OZONE_ABSORPTION      = vec3(0.4719e-3, 1.3656e-3, 0.0617e-3);
const float OZONE_CENTER          = 25.0;
const float OZONE_SCALE_HEIGHT    = 5.0;
const float OZONE_HALF_WIDTH      = 15.0; // for realtime

//Ground Parameters
const vec3  GROUND_ALBEDO         = vec3(0.20, 0.18, 0.15);



// == RNG stuff ==
uint pcg_hash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word  = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

float rand(inout uint rng) {
    rng = pcg_hash(rng);
    return float(rng >> 8u) * (1.0 / 16777216.0);
}

uint rngSeed(uvec2 px, uint frameNum) {
    uint idx = px.y * uint(iResolution.x) + px.x;
    return pcg_hash(idx ^ pcg_hash(frameNum));
}

// == SDF stuff and other utils ==
float sdf_sphere(vec3 p, vec3 center, float rad) {
    return length(center - p) - rad;
}

float smin(float a, float b, float k) {
    k *= 6.0;
    float h = max( k-abs(a-b), 0.0 )/k;
    return min( a, b ) - h*h*h*k*(1.0/6.0);
}

//define cloud 
float map(vec3 p) {
    float s1 = sdf_sphere(p, CLOUD_CENTER, CLOUD_RADIUS / 1.3);
    return s1;
}

vec3 generateRay(vec2 fragCoord) {
    vec2 uv = (fragCoord * 2.0 - iResolution.xy) / iResolution.y;
    return normalize(CAMERA_DIR + uv.x * TAN_HALF_FOV * CAMERA_RIGHT
                                + uv.y * TAN_HALF_FOV * CAMERA_UP);
}

bool intersectSphere(vec3 ro, vec3 rd, vec3 center, float R, out float t0, out float t1) {
    vec3  oc = ro - center;
    float b  = dot(rd, oc);
    float d  = length(oc);
    float h  = d - R;
    float c  = h * (d + R);
    float disc = b * b - c;
    if (disc < 0.0) return false;
    float s   = sqrt(disc);
    float t1p = -b + s;
    if (t1p < 0.0) return false;
    float t0p = (abs(t1p) > 1e-6) ? (c / t1p) : (-b - s);
    t0 = t0p;
    t1 = t1p;
    return true;
}

bool intersectScene(vec3 ro, vec3 rd,
                    out float tAtmo0,  out float tAtmo1,
                    out float tGround0, out float tGround1,
                    out bool  hitGround, inout uint rng)
{

    bool hitAtmo = intersectSphere(ro, rd, PLANET_CENTER,
                                   ATMOSPHERE_RADIUS, tAtmo0, tAtmo1);
    hitGround = hitAtmo &&
                intersectSphere(ro, rd, PLANET_CENTER,
                                PLANET_RADIUS, tGround0, tGround1);
    return hitAtmo;
}


// analytic entry/exit interval of the cloud volume
bool cloudInterval(vec3 ro, vec3 rd, out float t0, out float t1) {
    if (!intersectSphere(ro, rd, CLOUD_CENTER, CLOUD_RADIUS, t0, t1)) return false;
    t0 = max(t0, 0.0);
    return t1 > t0;
}

void basis(vec3 n, out vec3 t, out vec3 b) { // AI generated
    float s = n.z >= 0.0 ? 1.0 : -1.0;
    float a = -1.0 / (s + n.z);
    float c = n.x * n.y * a;
    t = vec3(1.0 + s * n.x * n.x * a, s * c, -s * n.x);
    b = vec3(c, s + n.y * n.y * a, -n.y);
}

// == phase functions ==
float HG_phase(float g, float cos_t) {
    cos_t = clamp(cos_t, -1.0, 1.0);
    float denom = max(1.0 + g * g - 2.0 * g * cos_t, 1e-6);
    return (1.0 - g * g) / (4.0 * PI * denom * sqrt(denom));
}

float phaseRayleigh(float c) {
    return (3.0 / (16.0 * PI)) * (1.0 + c * c);
}

float phaseMie(float g, float c) {
    float g2 = g * g;
    float denom = max(1.0 + g2 - 2.0 * g * c, 1e-4);
    return (3.0 / (8.0 * PI)) * ((1.0 - g2) * (1.0 + c * c))
         / ((2.0 + g2) * denom * sqrt(denom));
}

vec3 sample_HG_phase(vec3 dir, float g, inout uint rng) { // AI generated, this is inversion sampling
    float u1 = rand(rng);
    float u2 = rand(rng);

    float cos_theta;
    if (abs(g) < 1e-3) {
        cos_theta = 1.0 - 2.0 * u1;
    } else {
        float sq = (1.0 - g * g) / (1.0 - g + 2.0 * g * u1);
        cos_theta = (1.0 + g * g - sq * sq) / (2.0 * g);
    }

    float sin_theta = sqrt(max(0.0, 1.0 - cos_theta * cos_theta));
    float phi = 6.2831853 * u2;

    vec3 t, b;
    basis(dir, t, b);
    return sin_theta * cos(phi) * t + sin_theta * sin(phi) * b + cos_theta * dir;
}