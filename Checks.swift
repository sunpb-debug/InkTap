import AppKit

@main
struct Checks {
    static func main() {
        var test = Track()
        func add(_ t: Double, _ x: Double, _ strength: Double) -> (Reading, Bool)? {
            test.accept(.force(Reading(time:t,x:x,y:0.45,force:strength)))
        }
        precondition(add(0,0.4,1) == nil)
        precondition(add(0.01,0.4,30) == nil)
        precondition(add(0.02,0.41,30) == nil)
        precondition(add(0.03,0.42,30)?.1 == true)
        precondition(add(0.04,0.95,30)?.0.x ?? 1 < 0.44)
        precondition(add(0.05,0.43,30)?.0.x ?? 1 < 0.44)
        precondition(add(0.06,0.44,30)?.1 == false)
        precondition(add(0.07,0.5,0) == nil)
        precondition(add(0.08,0.52,30) == nil)
        precondition(add(0.25,0.53,30) == nil)
        precondition(add(0.26,0.54,30) == nil)
        precondition(add(0.27,0.55,30)?.1 == true)
        precondition(add(0.28,.nan,30) == nil)
        precondition(add(0.29,0.6,.infinity) == nil)
        _ = test.accept(.contacts(1,0.30))
        precondition(add(0.31,0.6,50) == nil)
        _ = test.accept(.contacts(0,0.32))
        precondition(add(0.36,0.6,50) == nil)
        precondition(add(0.52,0.6,50) == nil)
        precondition(add(0.53,0.6,50) == nil)
        precondition(add(0.54,0.6,50)?.1 == true)
        precondition(!test.continuous)
        test = Track()
        for i in 0...1199 {
            let time = Double(i) / 100
            _ = add(time,0.5 + 0.3 * sin(time * 5),50)
        }
        precondition(test.continuous && test.longest > 11.9 && test.usable == 1198)
        let ink = Ink(frame:NSRect(x:0,y:0,width:500,height:300))
        ink.add(Reading(time:0,x:0.5,y:0.5,force:20), begin:true)
        precondition(ink.lines[0].first == CGPoint(x:250,y:150))
        ink.add(Reading(time:0.01,x:0.6,y:0.4,force:20),begin:false)
        precondition(ink.lines.count == 1 && !ink.lines[0].dot)
        ink.add(Reading(time:0.8,x:0.7,y:0.7,force:30),begin:true)
        precondition(ink.lines.count == 2)
        ink.undo()
        precondition(ink.lines.count == 1)
        ink.reset()
        precondition(ink.lines.isEmpty)
        let zone = RegionPicker.rectangle(from:CGPoint(x:410,y:235),to:CGPoint(x:90,y:55),locked:false)
        precondition(zone == NSRect(x:90,y:55,width:320,height:180))
        let fixed = RegionPicker.rectangle(from:CGPoint(x:20,y:80),to:CGPoint(x:380,y:280),locked:true)
        precondition(abs(fixed.width/fixed.height-12194.0/7408.0)<0.001)
        ink.region = zone
        precondition(ink.map(.zero) == CGPoint(x:90,y:55))
        precondition(ink.map(CGPoint(x:1,y:1)) == CGPoint(x:410,y:235))
        precondition(ink.map(CGPoint(x:0.5,y:0.5)) == CGPoint(x:250,y:145))
        ink.add(Reading(time:0,x:0.25,y:0.75,force:30),begin:true)
        ink.region = nil
        precondition(ink.lines[0].first == CGPoint(x:170,y:190) && ink.lines[0].clip == zone)
        precondition(ink.map(CGPoint(x:1,y:1)) == CGPoint(x:500,y:300))
        ink.reset()
        print("PASS: rectangle, coordinate mapping, previous stroke masks, Shift ratio")
        var taps = TapDetector()
        for index in 0...7 {
            taps.sample(Reading(time:0.01*Double(index),x:index==0 ? 0.9 : 0.31,y:0.21,force:42))
        }
        precondition(taps.finish(at:0.1) == nil)
        precondition(taps.finish(at:0.4) == CGPoint(x:0.31,y:0.21))
        precondition(taps.finish(at:0.5) == nil)
        for mode in [Tool.segment,Tool.ellipse,Tool.arrow] {
            ink.shape(mode,from:CGPoint(x:0.1,y:0.1),to:CGPoint(x:0.9,y:0.9))
            precondition(ink.lines.last!.path.bounds.width > 390)
        }
        precondition(ink.lines.count == 3)
        print("PASS: isolated spike, two-point marks, coverage, hypotenuse checks")
        print("PASS: pressure, discontinuity, contact, smoothing, geometry, undo")
    }
}
