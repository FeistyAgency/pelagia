import Foundation
import simd

/// Low-precision ephemerides (Meeus / Schlyter). Good to a few arc-minutes for the Sun, about a third of a degree for the Moon.
enum Astro {
    static let rad = Double.pi/180
    static func rev(_ x: Double)->Double { x-360*floor(x/360) }
    static func j2000Days(_ t: Double)->Double { t/86400-10957.5 }           // unix seconds → days since J2000

    struct Body { var ra: Double; var dec: Double; var lon: Double; var dist: Double }
    static func obliquity(_ d: Double)->Double { 23.4393-3.563e-7*d }

    static func eclToEq(lon: Double, lat: Double, d: Double)->(Double,Double) {
        let e=obliquity(d)*rad,l=lon*rad,b=lat*rad
        let x=cos(b)*cos(l),y=cos(e)*cos(b)*sin(l)-sin(e)*sin(b),z=sin(e)*cos(b)*sin(l)+cos(e)*sin(b)
        return (atan2(y,x),asin(z))
    }
    static func sun(_ d: Double)->Body {
        let g=rev(357.529+0.98560028*d)*rad,q=280.459+0.98564736*d
        let L=q+1.915*sin(g)+0.020*sin(2*g); let (ra,dec)=eclToEq(lon:L,lat:0,d:d)
        return Body(ra:ra,dec:dec,lon:rev(L),dist:1.00014-0.01671*cos(g))
    }
    static func moon(_ d: Double)->Body {
        let Lp=218.316+13.176396*d,M=(134.963+13.064993*d)*rad,F=(93.272+13.229350*d)*rad,D=(297.850+12.190749*d)*rad,Ms=(357.529+0.98560028*d)*rad
        var lon=Lp+6.289*sin(M)+1.274*sin(2*D-M)+0.658*sin(2*D)+0.214*sin(2*M); lon += -0.186*sin(Ms)-0.114*sin(2*F)+0.059*sin(2*D-2*M)+0.057*sin(2*D-Ms-M)+0.053*sin(2*D+M)+0.046*sin(2*D-Ms)-0.041*sin(Ms-M)
        let lat=5.128*sin(F)+0.281*sin(M+F)+0.278*sin(M-F)+0.173*sin(2*D-F)
        let (ra,dec)=eclToEq(lon:lon,lat:lat,d:d); let dist=385001-20905*cos(M)-3699*cos(2*D-M)-2956*cos(2*D)
        return Body(ra:ra,dec:dec,lon:rev(lon),dist:dist)
    }
    static func lst(_ d: Double, lon: Double)->Double { rev(280.46061837+360.98564736629*d+lon)*rad }
    /// altitude, azimuth (compass, clockwise from north), radians
    static func altAz(_ b: Body, d: Double, lat: Double, lon: Double, parallax: Bool=false)->(alt: Double, az: Double) {
        let H=lst(d,lon:lon)-b.ra,p=lat*rad
        var alt=asin(sin(p)*sin(b.dec)+cos(p)*cos(b.dec)*cos(H)); let az=atan2(-cos(b.dec)*sin(H),sin(b.dec)*cos(p)-cos(b.dec)*cos(H)*sin(p))
        if parallax { alt -= 0.0166*cos(alt) }
        let deg=max(alt/rad,-1.0); alt += (1.02/tan((deg+10.3/(deg+5.11))*rad))/60*rad*(deg > -0.9 ? 1:0)   // refraction
        return (alt,az<0 ? az+2*Double.pi:az)
    }
    /// compass bearing + altitude → world vector. World +x is the direction the coast faces, +z is to its right.
    static func world(alt: Double, az: Double, facing: Double)->SIMD3<Float> {
        let r=az-facing*rad; return SIMD3<Float>(Float(cos(alt)*cos(r)),Float(sin(alt)),Float(cos(alt)*sin(r)))
    }
    static func illum(_ d: Double)->(frac: Double, waxing: Bool, age: Double) {
        let e=rev(moon(d).lon-sun(d).lon); return ((1-cos(e*rad))/2,e<180,e/360)
    }
    /// rows that turn world vectors into equatorial ones, so the constellations are where they really are tonight
    static func starRows(_ d: Double, lat: Double, lon: Double, facing: Double)->(SIMD3<Float>,SIMD3<Float>,SIMD3<Float>) {
        let t=lst(d,lon:lon),p=lat*rad
        let up=SIMD3<Double>(cos(p)*cos(t),cos(p)*sin(t),sin(p)),north=SIMD3<Double>(-sin(p)*cos(t),-sin(p)*sin(t),cos(p)),east=SIMD3<Double>(-sin(t),cos(t),0)
        let f=facing*rad; let X=north*cos(f)+east*sin(f), Z = -north*sin(f)+east*cos(f)
        return (SIMD3<Float>(SIMD3<Double>(X.x,up.x,Z.x)),SIMD3<Float>(SIMD3<Double>(X.y,up.y,Z.y)),SIMD3<Float>(SIMD3<Double>(X.z,up.z,Z.z)))
    }
    static func riseSet(_ t: Double, lat: Double, lon: Double)->(rise: Double?, set: Double?) {
        var r: Double?,s: Double?; let day=86400.0; let start=t-6*3600; var pa=altAz(sun(j2000Days(start)),d:j2000Days(start),lat:lat,lon:lon).alt
        for k in 1...180 { let u=start+Double(k)*day/144; let a=altAz(sun(j2000Days(u)),d:j2000Days(u),lat:lat,lon:lon).alt; let h = -0.0145
            if pa<h&&a>=h&&(r==nil||r!<t) { r=u-600*(a-h)/(a-pa) }; if pa>=h&&a<h&&(s==nil||s!<t) { s=u-600*(h-a)/(pa-a) }; pa=a }
        return (r,s)
    }
    /// brightest stars: RA hours, Dec degrees, magnitude, B-V
    static let bright: [(Double,Double,Double,Double)] = [
        (6.752,-16.716,-1.46,0.0),(6.399,-52.696,-0.74,0.15),(14.660,-60.834,-0.27,0.71),(14.261,19.182,-0.05,1.23),(18.616,38.784,0.03,0),(5.278,45.998,0.08,0.8),(5.242,-8.202,0.13,-0.03),(7.655,5.225,0.34,0.42),(1.629,-57.237,0.46,-0.16),(5.919,7.407,0.50,1.85),
        (14.064,-60.373,0.61,-0.23),(19.846,8.868,0.76,0.22),(12.443,-63.099,0.76,-0.24),(4.599,16.509,0.86,1.54),(16.490,-26.432,0.96,1.83),(13.420,-11.161,0.97,-0.23),(7.755,28.026,1.14,1.0),(22.961,-29.622,1.16,0.09),(12.795,-59.689,1.25,-0.23),(20.690,45.280,1.25,0.09),
        (10.140,11.967,1.39,-0.11),(6.977,-28.972,1.50,-0.21),(7.577,31.888,1.58,0.03),(12.519,-57.113,1.64,1.59),(17.560,-37.104,1.62,-0.22),(5.419,6.350,1.64,-0.22),(5.438,28.608,1.65,-0.13),(9.220,-69.717,1.68,0),(5.604,-1.202,1.69,-0.18),(22.137,-46.961,1.74,-0.13),
        (5.679,-1.943,1.77,-0.2),(12.900,55.960,1.77,-0.02),(11.062,61.751,1.79,1.07),(3.405,49.861,1.79,0.48),(7.140,-26.393,1.84,0.68),(18.403,-34.385,1.85,-0.03),(8.375,-59.510,1.86,1.28),(13.792,49.313,1.86,-0.19),(17.622,-42.998,1.87,0.4),(5.992,44.947,1.90,0.03),
        (16.811,-69.028,1.92,1.44),(6.629,16.399,1.92,0),(20.427,-56.735,1.94,-0.2),(8.159,-47.337,1.78,-0.22),(8.745,-54.709,1.96,0.04),(2.530,89.264,1.98,0.6),(6.378,-17.956,1.98,-0.23),(9.460,-8.659,1.98,1.44),(2.120,23.462,2.00,1.15),(0.726,-17.987,2.02,1.02),
        (18.921,-26.297,2.02,-0.22),(14.111,-36.370,2.06,0.99),(5.795,-9.670,2.06,-0.17),(0.140,29.091,2.06,-0.11),(1.162,35.621,2.05,1.58),(14.845,74.155,2.08,1.47),(22.711,-46.885,2.10,1.6),(17.582,12.560,2.08,0.15),(3.136,40.956,2.12,-0.05),(11.818,14.572,2.13,0.09),
        (12.692,-48.960,2.17,-0.01),(9.285,-59.275,2.25,0.18),(8.060,-40.003,2.25,-0.26),(9.133,-43.433,2.21,1.66),(15.578,26.715,2.23,-0.02),(5.533,-0.299,2.23,-0.22),(20.370,40.257,2.20,0.68),(0.675,56.537,2.23,1.17),(0.153,59.150,2.27,0.34),(16.006,-22.622,2.32,-0.12),
        (13.665,-53.466,2.30,-0.22),(14.699,-47.388,2.30,-0.2),(16.836,-34.293,2.29,1.15),(11.031,56.382,2.37,-0.02),(11.897,53.695,2.44,0),(12.257,57.033,3.31,0.08),(13.399,54.925,2.27,0.02),(0.945,60.717,2.47,-0.15),(12.252,-58.749,2.80,-0.23),(17.708,-39.030,2.41,-0.22),
        (17.530,-37.296,2.69,-0.22),(16.353,-25.593,2.89,0.13),(16.091,-19.805,2.62,-0.07),(18.350,-29.828,2.70,1.38),(18.466,-25.421,2.81,1.04),(19.044,-29.880,2.59,0.08),(19.163,-21.024,2.89,0.35),(5.588,-5.910,2.77,-0.24),(5.243,-8.202,3.5,0),(3.791,24.105,2.87,-0.09),(3.819,24.053,3.63,-0.08),(3.747,24.113,3.70,-0.11),(3.772,23.948,4.18,-0.06),(3.763,24.367,3.87,-0.07),(19.512,27.960,3.08,1.13),(20.770,33.970,2.46,1.03),(19.749,45.131,2.87,-0.03)]
    static var starTable: [SIMD4<Float>] { bright.map { s in let a=s.0*15*rad,d=s.1*rad; return SIMD4<Float>(Float(cos(d)*cos(a)),Float(cos(d)*sin(a)),Float(sin(d)),Float(s.2+100*max(0,min(9,(s.3*10).rounded())))) } }
}

struct Spot: Codable {
    struct Month: Codable { var hs:[Double]; var tp:[Double]; var sdir: Double; var wind:[Double]; var wdir: Double; var wcon: Double; var cloud:[Double]; var rain: Double; var p:[Double]; var air:[Double]; var sst: Double }
    var name: String; var region: String; var lat: Double; var lon: Double; var facing: Double; var sand: String
    var tide: [String:[Double]]?; var rms: Double?; var months: [Month]
    static let all: [Spot] = {
        guard let u=Paths.resource("spots.json"), let d=try? Data(contentsOf:u), let s=try? JSONDecoder().decode([Spot].self,from:d) else { fatalError("spots.json missing") }
        return s }()
    /// Pick the nearest famous break from the clock's time zone. Nothing leaves the machine.
    static var home: Spot {
        let z=TimeZone.current.identifier; let map=["Asia/Makassar":"Uluwatu","Asia/Jakarta":"Uluwatu","Asia/Singapore":"Uluwatu","Australia/Sydney":"Bondi","Australia/Melbourne":"Bondi","Australia/Brisbane":"Bondi","Australia/Hobart":"Bondi","Australia/Perth":"Margaret River","Pacific/Honolulu":"Pipeline","Europe/Lisbon":"Nazaré","Pacific/Tahiti":"Teahupo'o","Africa/Johannesburg":"Jeffreys Bay","America/Los_Angeles":"Mavericks","America/Vancouver":"Tofino","Europe/Paris":"Hossegor","Europe/Madrid":"Hossegor","Europe/London":"Thurso","Europe/Oslo":"Unstad","Pacific/Auckland":"Raglan","Asia/Tokyo":"Chiba","Pacific/Fiji":"Cloudbreak","Africa/Windhoek":"Skeleton Bay","America/New_York":"Montauk"]
        if let n=map[z], let s=all.first(where:{$0.name==n}) { return s }
        let lon=Double(TimeZone.current.secondsFromGMT())/240; return all.min { abs($0.lon-lon)<abs($1.lon-lon) }!
    }
    /// Height above mean sea level from harmonic constituents.
    func tideHeight(_ t: Double)->Double {
        guard let c=tide else { return 0 }
        let h=t/3600-262980.0,D=h/24; let T=15*(h+12); let s=218.3164477+13.17639648*D,hh=280.46646+0.98564736*D,p=83.3532465+0.11140353*D   // hours since J2000 noon
        let V:[String:Double]=["M2":2*T-2*s+2*hh,"S2":2*T,"N2":2*T-3*s+2*hh+p,"K2":2*T+2*hh,"K1":T+hh-90,"O1":T-2*s+hh+90,"P1":T-hh+90,"Q1":T-3*s+hh+p+90,"M4":4*T-4*s+4*hh,"MF":2*s]
        var z=0.0; for (k,a) in c { let v=Astro.rev(V[k] ?? 0)*Astro.rad; z += a[0]*cos(v)+a[1]*sin(v) }; return z
    }
}
