import Foundation

enum NavigationMath {
    static func wrap(_ degrees: Double) -> Double { (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) }
    static func relative(bearing: Double, heading: Double) -> Double { wrap(bearing-heading+180)-180 }
    static func sector(_ relative: Double) -> Int { Int((wrap(relative)/45).rounded()) % 8 }
    static func bearing(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let a=lat1 * .pi/180, b=lat2 * .pi/180, d=(lon2-lon1) * .pi/180
        return wrap(atan2(sin(d)*cos(b), cos(a)*sin(b)-sin(a)*cos(b)*cos(d)) * 180 / .pi)
    }
    // State 0 stopped, 1 waiting, 2 within GPS uncertainty, 3 directional guidance.
    static func state(distance: Double, accuracy: Double, baseAccuracy: Double, positionAge: Double,
                      headingAccuracy: Double, headingAge: Double, trueHeading: Double) -> Int {
        guard [distance,accuracy,baseAccuracy,positionAge].allSatisfy({ $0.isFinite }),
              distance >= 0, accuracy >= 0, accuracy <= 25, baseAccuracy >= 0, baseAccuracy <= 15,
              positionAge >= -2, positionAge <= 10 else { return 1 }
        if distance <= max(15, accuracy+baseAccuracy+5) { return 2 }
        guard headingAccuracy.isFinite, headingAccuracy >= 0, headingAccuracy <= 25,
              headingAge.isFinite, headingAge >= -2, headingAge <= 5,
              trueHeading.isFinite, trueHeading >= 0, trueHeading < 360,
              distance > 2*accuracy+baseAccuracy else { return 1 }
        return 3
    }
}
