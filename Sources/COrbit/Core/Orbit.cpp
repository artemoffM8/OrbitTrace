#include "Orbit.h"
#include "../ThirdParty/SGP4/SGP4.h"
#include <cmath>
#include <cstdio>
#include <new>

namespace {
constexpr double pi=3.14159265358979323846, rad=pi/180., a=6378.137;
constexpr double flattening=1./298.257223563, e2=flattening*(2-flattening);
inline double julian(double seconds) {return seconds/86400.+2440587.5;}
inline double magnitude(OVector p){return std::hypot(p.x,p.y,p.z);}
OVector earthFixed(OVector p, double theta) {
    const double c=std::cos(theta),s=std::sin(theta);
    return {c*p.x+s*p.y,-s*p.x+c*p.y,p.z};
}
}
struct OrbitRef {elsetrec seed; double epoch,span;};
static OrbitRef *makeOrbit(OElements e, double span) {
    // The bundled GP catalog is limited to numbered, low Earth orbit objects.
    // The local elsetrec label allows nine digits plus a terminator.
    if(e.catalog<1 || e.catalog>999999999 ||
       !(e.epochUTC>0 && e.epochUTC<4102444800. && e.revPerDay>8 && e.revPerDay<17 &&
         e.eccentricity>=0 && e.eccentricity<0.2 && e.inclination>=0 && e.inclination<=180 &&
         e.ascendingNode>=0 && e.ascendingNode<360 && e.pericenter>=0 && e.pericenter<360 &&
         e.anomaly>=0 && e.anomaly<360 && std::abs(e.bstar)<1 &&
         std::abs(e.meanDot)<1 && std::abs(e.meanDDot)<1))return nullptr;
    char id[10]={};std::snprintf(id,sizeof(id),"%05d",e.catalog);
    auto o=new(std::nothrow) OrbitRef{};
    if(!o)return nullptr;
    o->epoch=e.epochUTC;o->span=span;
    // Epoch in days since 1949-12-31. Convert GP derivatives to radians per minute^n.
    const bool ok=SGP4Funcs::sgp4init(wgs72,'i',id,e.epochUTC/86400.+7306.,
          e.bstar,e.meanDot*pi/1036800.,e.meanDDot*2*pi/2985984000.,e.eccentricity,
          e.pericenter*rad,e.inclination*rad,e.anomaly*rad,e.revPerDay*pi/720.,e.ascendingNode*rad,o->seed);
    if(!ok || o->seed.error || o->seed.altp<0){delete o;return nullptr;}
    return o;
}
OrbitRef *orbCreate(OElements e){return makeOrbit(e,86400.);}
OrbitRef *orbCreateWide(OElements e){return makeOrbit(e,172800.);}
void orbFree(OrbitRef *o){delete o;}
double orbSidereal(double t){return SGP4Funcs::gstime_SGP4(julian(t));}
OVector orbSun(double seconds) {
    // Low precision solar direction for lighting only, USNO approximate solar coordinates.
    const double d=julian(seconds)-2451545.;
    const double g=(357.529+0.98560028*d)*rad;
    const double l=(280.459+0.98564736*d+1.915*std::sin(g)+0.020*std::sin(2*g))*rad;
    const double e=(23.439-0.00000036*d)*rad;
    return earthFixed({std::cos(l),std::cos(e)*std::sin(l),std::sin(e)*std::sin(l)},orbSidereal(seconds));
}
bool orbState(const OrbitRef *o, double t, OState *out) {
    if (!o || !out || !std::isfinite(t) || std::abs(t-o->epoch)>o->span)return false;
    // SGP4 mutates its working record. Copy to keep arbitrary seeks deterministic.
    auto record=o->seed;
    double r[3],v[3];
    if(!SGP4Funcs::sgp4(record,(t-o->epoch)/60.,r,v) || record.error)return false;
    OState x{};
    x.teme={r[0],r[1],r[2]};x.velocity={v[0],v[1],v[2]};
    x.fixed=earthFixed(x.teme,orbSidereal(t)); x.speed=magnitude(x.velocity);
    const auto p=x.fixed;
    double xy=std::hypot(p.x,p.y);
    double lat=std::atan2(p.z,xy*(1-e2));
    for(int i=0;i<7;i++){
        double s=std::sin(lat);
        lat=std::atan2(p.z+a*e2*s/std::sqrt(1-e2*s*s),xy);
    }
    double s=std::sin(lat);
    x.altitude=xy*std::cos(lat)+p.z*s-a*std::sqrt(1.-e2*s*s);
    x.longitude=std::atan2(p.y,p.x)/rad;x.latitude=lat/rad;
    auto sun=orbSun(t);
    double along=p.x*sun.x+p.y*sun.y+p.z*sun.z;
    x.eclipse=along<0 && p.x*p.x+p.y*p.y+p.z*p.z-along*along<a*a;
    if(!(x.altitude>0 && x.altitude<10000 && x.speed>0 && x.speed<15))return false;
    *out=x;
    return true;
}

// Scan a single vehicle. The archive retains one compact line of sight per
// above-horizon second, never a dense array of OState for all 86,401 seconds.
static double dot(OVector a,OVector b){return a.x*b.x+a.y*b.y+a.z*b.z;}
int orbScan(const OrbitRef *o,double start,OSite eye,OPacked *out,int capacity){
    if(!o || !out || capacity<86401 || !std::isfinite(start) ||
       std::abs(start-o->epoch)>o->span || std::abs(start+86400.-o->epoch)>o->span)return -1;
    auto fixed=[&](int t,OVector &result)->bool{
        auto record=o->seed;
        double r[3],v[3];
        if(!SGP4Funcs::sgp4(record,(start+t-o->epoch)/60.,r,v) || record.error)return false;
        result=earthFixed({r[0],r[1],r[2]},orbSidereal(start+t));
        return std::isfinite(result.x+result.y+result.z);
    };
    int count=0;
    auto emit=[&](OVector p,int t){
        OVector d{p.x-eye.position.x,p.y-eye.position.y,p.z-eye.position.z};
        double height=dot(d,eye.up);
        if(height<0)return;
        double x=dot(d,eye.east),y=dot(d,eye.north);
        double az=std::atan2(x,y)/rad;
        if(az<0)az+=360.;
        auto sun=orbSun(start+t);
        double along=dot(p,sun);
        bool shade=along<0 && dot(p,p)-along*along<a*a;
        auto &v=out[count++];
        v.tick=t;v.az=float(az);if(v.az>=360)v.az=0;
        v.alt=float(std::atan2(height,std::hypot(x,y))/rad);
        v.signedRange=float((shade?-1.:1.)*std::sqrt(dot(d,d)));
        double z=dot(sun,eye.up);
        v.sun=float(std::asin(z>1?1:z< -1?-1:z)/rad);
    };
    const double base=dot(eye.position,eye.up);
    OVector left{};
    if(!fixed(0,left))return -1;
    // A conservative 80 km margin exceeds the chord error of a 90 s LEO arc.
    // Evaluate every second in all bins that can touch the geometric horizon.
    for(int t=0;t<86400;t+=90){
        OVector right{};
        if(!fixed(t+90,right))return -1;
        if(dot(left,eye.up)>=base-80 || dot(right,eye.up)>=base-80){
            emit(left,t);
            for(int j=1;j<90;j++){OVector p{};if(!fixed(t+j,p))return -1;emit(p,t+j);}
        }
        left=right;
    }
    emit(left,86400);
    return count;
}
