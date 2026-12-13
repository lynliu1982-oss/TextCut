import AppKit
let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1024,pixelsHigh:1024,bitsPerSample:8,samplesPerPixel:3,hasAlpha:false,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
NSColor(calibratedRed:0.06,green:0.09,blue:0.16,alpha:1).setFill()
NSRect(x:0,y:0,width:1024,height:1024).fill()
for i in 0...2 {
    (i == 1 ? NSColor.white : NSColor.systemMint).setFill()
    NSBezierPath(roundedRect:NSRect(x:190,y:CGFloat(260+i*190),width:i == 1 ? 355:644,height:118),xRadius:59,yRadius:59).fill()
}
let play = NSBezierPath()
play.move(to:NSPoint(x:638,y:395))
play.line(to:NSPoint(x:835,y:509))
play.line(to:NSPoint(x:638,y:623))
play.close()
play.fill()
try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"Sources/Assets.xcassets/AppIcon.appiconset/icon.png"))
