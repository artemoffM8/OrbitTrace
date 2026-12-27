#ifndef ORBIT_BRIDGE_H
#define ORBIT_BRIDGE_H
#include <stdbool.h>
#ifdef __cplusplus
extern "C" {
#endif
/// Opaque SGP4 seed for repeated propagation at arbitrary timestamps.
typedef struct OrbitRef OrbitRef;
/// Cartesian vector in the frame and units of its enclosing object.
typedef struct { double x,y,z; } OVector;
/// GP elements with a UTC Unix epoch, angles in degrees and motion in revolutions per day.
typedef struct {
    int catalog;
    double epochUTC,revPerDay,eccentricity,inclination,ascendingNode,pericenter,anomaly;
    double bstar,meanDot,meanDDot;
} OElements;
/// TEME and Earth-fixed positions in km, velocity in km/s and geodetic angles in degrees.
typedef struct {
    OVector teme, velocity, fixed;
    double altitude,speed,latitude,longitude;
    bool eclipse;
} OState;

OrbitRef *orbCreate(OElements elements);
OrbitRef *orbCreateWide(OElements elements);
/// Compact optical sample. Negative range encodes eclipse.
typedef struct { int tick; float az,alt,signedRange,sun; } OPacked;
/// Earth-fixed observer in km with a local orthonormal basis.
typedef struct { OVector position,east,north,up; } OSite;
int orbScan(const OrbitRef *ref, double startUTC, OSite eye, OPacked *out, int capacity);
void orbFree(OrbitRef *ref);
bool orbState(const OrbitRef *ref, double utcSeconds, OState *output);
OVector orbSun(double utcSeconds);
double orbSidereal(double utcSeconds);
#ifdef __cplusplus
}
#endif
#endif
