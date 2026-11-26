import Foundation
@main struct NavigationMathChecks {
    static func main() {
        func close(_ a: Double, _ b: Double) { precondition(abs(a-b)<0.001, "\(a) != \(b)") }
        close(NavigationMath.relative(bearing:10,heading:350),20)
        close(NavigationMath.relative(bearing:350,heading:10),-20)
        for i in 0..<8 { precondition(NavigationMath.sector(Double(i)*45)==i) }
        precondition(NavigationMath.sector(359)==0)
        precondition(NavigationMath.sector(-45)==7)
        let ahead = NavigationMath.indoor(dx:0,dz:-2,forwardX:0,forwardZ:-1,tracking:true,age:0.1)
        precondition(ahead.state==3); close(ahead.angle,0); close(ahead.distance!,2)
        close(NavigationMath.indoor(dx:2,dz:0,forwardX:0,forwardZ:-1,tracking:true,age:0.1).angle,90)
        close(NavigationMath.indoor(dx:-2,dz:0,forwardX:0,forwardZ:-1,tracking:true,age:0.1).angle,-90)
        precondition(NavigationMath.indoor(dx:0.3,dz:0.2,forwardX:0,forwardZ:-1,tracking:true,age:0.1).state==2)
        precondition(NavigationMath.indoor(dx:0,dz:-2,forwardX:0,forwardZ:0.1,tracking:true,age:0.1).state==1)
        precondition(NavigationMath.indoor(dx:0,dz:-2,forwardX:0,forwardZ:-1,tracking:false,age:0.1).state==1)
        precondition(NavigationMath.indoor(dx:0,dz:-2,forwardX:0,forwardZ:-1,tracking:true,age:2).state==1)
        precondition(NavigationMath.indoor(dx:Double.nan,dz:-2,forwardX:0,forwardZ:-1,tracking:true,age:0.1).state==1)
        print("PASS indoor metre-scale distance, left/right/forward, near base, stale tracking, phone tilt and invalid pose checks")
        print("PASS angle wrapping and eight direction sectors")
    }
}
