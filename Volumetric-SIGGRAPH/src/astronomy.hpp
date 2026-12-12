#pragma once

struct Vec3 {
    double x, y, z;
};

class SolarPositionAlgorithm {
public:
    static constexpr double LAT_DEG   = 40.1050;
    static constexpr double LON_DEG   = -88.2261;
    static constexpr double ELEV_M    = 228.0;
    static constexpr double PRESS_MB  = 1010.0;
    static constexpr double TEMP_C    = 15.0;
    static constexpr double DELTA_T   = 69.2;

    struct PrecomputedSite {
        double lat_rad;
        double lon_deg;
        double sin_lat;
        double cos_lat;
        double x_site;
        double y_site;
        double refract_factor;
    };

    static PrecomputedSite make_site();
    static Vec3 compute(int year, int month, int day, int hour, int minute, double second);
};
