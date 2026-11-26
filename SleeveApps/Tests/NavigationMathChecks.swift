import Foundation
@main struct NavigationMathChecks {
    static func main() {
        func close(_ a: Double, _ b: Double) { precondition(abs(a-b)<0.001, "\(a) != \(b)") }
        close(NavigationMath.bearing(lat1:0,lon1:0,lat2:1,lon2:0),0)
        close(NavigationMath.bearing(lat1:0,lon1:0,lat2:0,lon2:1),90)
        close(NavigationMath.bearing(lat1:0,lon1:0,lat2:-1,lon2:0),180)
        close(NavigationMath.bearing(lat1:0,lon1:0,lat2:0,lon2:-1),270)
        close(NavigationMath.bearing(lat1:0,lon1:179,lat2:0,lon2:-179),90)
        close(NavigationMath.relative(bearing:10,heading:350),20)
        close(NavigationMath.relative(bearing:350,heading:10),-20)
        for i in 0..<8 { precondition(NavigationMath.sector(Double(i)*45)==i) }
        precondition(NavigationMath.sector(359)==0)
        precondition(NavigationMath.sector(-45)==7)
        func state(_ distance:Double=100, accuracy:Double=5, baseAccuracy:Double=5, age:Double=1, compass:Double=10, compassAge:Double=1, heading:Double=90)->Int {
            NavigationMath.state(distance:distance,accuracy:accuracy,baseAccuracy:baseAccuracy,positionAge:age,headingAccuracy:compass,headingAge:compassAge,trueHeading:heading)
        }
        precondition(state()==3)
        precondition(state(5)==2)
        precondition(state(5,compass: -1)==2) // Nearby indication does not need heading.
        precondition(state(accuracy:26)==1)
        precondition(state(accuracy:-1)==1)
        precondition(state(baseAccuracy:16)==1)
        precondition(state(age:11)==1)
        precondition(state(age: -10)==1)
        precondition(state(compass: -1)==1)
        precondition(state(compass:26)==1)
        precondition(state(compassAge:6)==1)
        precondition(state(heading:-1)==1)
        precondition(state(heading:Double.nan)==1)
        precondition(state(Double.nan)==1)
        precondition(state(45,accuracy:20,baseAccuracy:10)==1) // Too close for a dependable bearing.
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
        print("PASS navigation bearings, sectors, uncertainty, stale GPS/heading and dateline checks")
    }
}
