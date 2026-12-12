import AppKit
let directory = URL(fileURLWithPath:"App/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
let bitmap = CGContext(data:nil,width:1024,height:1024,bitsPerComponent:8,bytesPerRow:4096,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
let context = NSGraphicsContext(cgContext:bitmap,flipped:false)
NSGraphicsContext.current = context
let bounds = NSRect(x:0,y:0,width:1024,height:1024)
NSGradient(colors:[NSColor(red:0.06,green:0.05,blue:0.22,alpha:1),NSColor(red:0.22,green:0.14,blue:0.75,alpha:1)])!.draw(in:bounds,angle:55)
let mark = NSBezierPath()
mark.move(to:NSPoint(x:245,y:265))
mark.line(to:NSPoint(x:370,y:759))
mark.line(to:NSPoint(x:654,y:265))
mark.line(to:NSPoint(x:779,y:759))
mark.lineWidth = 122
mark.lineCapStyle = .round
mark.lineJoinStyle = .round
NSColor.white.setStroke()
mark.stroke()
let star = NSBezierPath()
for i in 0..<8 {
 let a = Double(i)*Double.pi/4
 let r = i%2 == 0 ? 99.0 : 35.0
 let p = NSPoint(x:765+r*cos(a),y:772+r*sin(a))
 if i == 0 {star.move(to:p)} else {star.line(to:p)}
}
star.close()
NSColor(red:0.25,green:0.94,blue:1,alpha:1).setFill()
star.fill()
bitmap.flush()
let image = NSBitmapImageRep(cgImage:bitmap.makeImage()!)
try image.representation(using:.png,properties:[:])!.write(to:directory.appendingPathComponent("Nova.png"))
let contents = #"{"images":[{"filename":"Nova.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#
try Data(contents.utf8).write(to:directory.appendingPathComponent("Contents.json"))
try Data(#"{"info":{"author":"xcode","version":1}}"#.utf8).write(to:directory.deletingLastPathComponent().appendingPathComponent("Contents.json"))
