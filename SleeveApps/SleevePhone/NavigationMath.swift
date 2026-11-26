import Foundation

enum NavigationMath {
    static func wrap(_ degrees: Double) -> Double { (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) }
    static func relative(bearing: Double, heading: Double) -> Double { wrap(bearing-heading+180)-180 }
    static func sector(_ relative: Double) -> Int { Int((wrap(relative)/45).rounded()) % 8 }
    static func indoor(dx: Double, dz: Double, forwardX: Double, forwardZ: Double, tracking: Bool, age: Double) -> (state: Int, distance: Double?, angle: Double) {
        guard tracking, age.isFinite, age >= 0, age <= 1, [dx,dz,forwardX,forwardZ].allSatisfy({ $0.isFinite }) else { return (1,nil,0) }
        let distance = hypot(dx,dz)
        if distance <= 0.65 { return (2,distance,0) }
        let length = hypot(forwardX,forwardZ)
        guard length >= 0.35 else { return (1,distance,0) }
        let right = dx*(-forwardZ)+dz*forwardX
        let ahead = dx*forwardX+dz*forwardZ
        return (3,distance,relative(bearing: atan2(right,ahead)*180 / .pi, heading: 0))
    }

}
