#include "astronomy.hpp"

#include <algorithm>
#include <cmath>

using std::asin;
using std::atan;
using std::atan2;
using std::clamp;
using std::cos;
using std::floor;
using std::fmod;
using std::remainder;
using std::sin;
using std::tan;

namespace {
constexpr double PI      = 3.14159265358979323846;
constexpr double DEG2RAD = PI / 180.0;
constexpr double RAD2DEG = 180.0 / PI;
constexpr double TWO_PI  = 2.0 * PI;

double clamp_unit(double v) {
    return clamp(v, -1.0, 1.0);
}

int days_from_civil(int y, int m, int d) {
    y -= (m <= 2);
    const int era = (y >= 0 ? y : y - 399) / 400;
    const int yoe = y - era * 400;
    const int doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
    const int doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + doe - 719468;
}

int weekday_sun0(int y, int m, int d) {
    return ((days_from_civil(y, m, d) % 7) + 4 + 7) % 7;
}

int first_sunday(int y, int m) {
    return 1 + (7 - weekday_sun0(y, m, 1)) % 7;
}
bool is_dst(int year, int month, int day, int hour) {
    if (month < 3 || month > 11) return false;
    if (month > 3 && month < 11) return true;
    if (month == 3) {
        const int start = first_sunday(year, 3) + 7;
        if (day != start) return day > start;
        return hour >= 2;
    }
    const int end = first_sunday(year, 11);
    if (day != end) return day < end;
    return hour < 2;
}

double julian_day(int year, int month, int day, int hour, int minute, double second) {
    int y = year, m = month;
    if (m <= 2) { y -= 1; m += 12; }

    const double d_frac = day + (hour + (minute + second / 60.0) / 60.0) / 24.0;
    const int a = static_cast<int>(floor(y / 100.0));
    const int b = 2 - a + static_cast<int>(floor(a / 4.0));
    return floor(365.25 * (y + 4716)) + floor(30.6001 * (m + 1)) + d_frac + b - 1524.5;
}
} 

SolarPositionAlgorithm::PrecomputedSite SolarPositionAlgorithm::make_site() {
    const double lat_r = LAT_DEG * DEG2RAD;
    const double u = atan(0.99664719 * tan(lat_r));
    const double x = cos(u) + (ELEV_M / 6378140.0) * cos(lat_r);
    const double y = 0.99664719 * sin(u) + (ELEV_M / 6378140.0) * sin(lat_r);
    const double rf = (PRESS_MB / 1010.0) * (283.0 / (273.0 + TEMP_C)) * (1.02 / 60.0);

    return PrecomputedSite{lat_r, LON_DEG, sin(lat_r), cos(lat_r), x, y, rf};
}

Vec3 SolarPositionAlgorithm::compute(int year, int month, int day,
                                     int hour, int minute, double second) {
    static const PrecomputedSite site = make_site();

    const double utc_offset_hours = is_dst(year, month, day, hour) ? 5.0 : 6.0;
    const double jd = julian_day(year, month, day, hour, minute, second) + utc_offset_hours / 24.0;

    const double jc  = (jd - 2451545.0) / 36525.0;                       
    const double jce = (jd + DELTA_T / 86400.0 - 2451545.0) / 36525.0;    

    const double M = fmod(6.24004077 + 628.301955 * jce, TWO_PI);         
    double lambda_rad = 4.895048 + 628.331951 * jce
                      + (0.033417 - 0.000084 * jce) * sin(M)
                      + 0.000351 * sin(2.0 * M);
    const double r_au = 1.000140 - (0.016708 - 0.000042 * jce) * cos(M)
                      - 0.000141 * cos(2.0 * M);
    lambda_rad = fmod(lambda_rad + (-20.4898 / (3600.0 * r_au)) * DEG2RAD, TWO_PI);

    const double eps_rad = 0.409093 - 0.000227 * jce;

    const double alpha_rad = atan2(sin(lambda_rad) * cos(eps_rad), cos(lambda_rad));
    const double delta_rad = asin(clamp_unit(sin(eps_rad) * sin(lambda_rad)));

    double nu0_deg = 280.46061837 + 360.98564736629 * (jd - 2451545.0)
                   + 0.000387933 * jc * jc - (jc * jc * jc) / 38710000.0;
    nu0_deg = fmod(nu0_deg, 360.0);
    const double h_rad = remainder((nu0_deg + site.lon_deg) * DEG2RAD - alpha_rad, TWO_PI);

    const double xi_rad = (8.794 / (3600.0 * r_au)) * DEG2RAD;
    const double sin_xi = sin(xi_rad);
    const double sin_h = sin(h_rad), cos_h = cos(h_rad);
    const double sin_d = sin(delta_rad), cos_d = cos(delta_rad);

    const double d_alpha_rad = atan2(-site.x_site * sin_xi * sin_h,
                                     cos_d - site.x_site * sin_xi * cos_h);
    const double delta_prime_rad = atan2((sin_d - site.y_site * sin_xi) * cos(d_alpha_rad),
                                         cos_d - site.x_site * sin_xi * cos_h);
    const double h_prime_rad = h_rad - d_alpha_rad;

    const double sin_dp = sin(delta_prime_rad);
    const double cos_dp = cos(delta_prime_rad);
    const double sin_hp = sin(h_prime_rad);
    const double cos_hp = cos(h_prime_rad);

    const double e0_deg = asin(clamp_unit(site.sin_lat * sin_dp + site.cos_lat * cos_dp * cos_hp)) * RAD2DEG;

    double delta_e_deg = 0.0;
    if (e0_deg > -1.0) { 
        const double tan_arg = (e0_deg + 10.3 / (e0_deg + 5.11)) * DEG2RAD;
        delta_e_deg = site.refract_factor / tan(tan_arg);
    }

    const double e_deg = e0_deg + delta_e_deg;

    const double gamma_deg = atan2(sin_hp, cos_hp * site.sin_lat - tan(delta_prime_rad) * site.cos_lat) * RAD2DEG;
    const double phi_north_deg = fmod(gamma_deg + 180.0 + 360.0, 360.0); 

    const double e_rad = e_deg * DEG2RAD;
    const double phi_rad = phi_north_deg * DEG2RAD;
    const double cos_e = cos(e_rad);

    return Vec3{cos_e * sin(phi_rad), sin(e_rad), -cos_e * cos(phi_rad)}; //return sun position 
}
