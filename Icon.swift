import CoreGraphics
import Foundation
import ImageIO
let c = CGContext(data:nil,width:1024,height:1024,bitsPerComponent:8,bytesPerRow:4096,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
c.setFillColor(red:0.07,green:0.08,blue:0.13,alpha:1)
c.fill(CGRect(x:0,y:0,width:1024,height:1024))
for i in 0...2 {
    c.setFillColor(red:i == 1 ? 1:0.39,green:i == 1 ? 1:0.42,blue:1,alpha:1)
    c.addPath(CGPath(roundedRect:CGRect(x:190,y:CGFloat(260+i*190),width:i == 1 ? 355:644,height:118),cornerWidth:59,cornerHeight:59,transform:nil))
    c.fillPath()
}
c.move(to:CGPoint(x:638,y:395))
c.addLine(to:CGPoint(x:835,y:509))
c.addLine(to:CGPoint(x:638,y:623))
c.fillPath()
let url = URL(fileURLWithPath:"Sources/Assets.xcassets/AppIcon.appiconset/icon.png")
let dest = CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
CGImageDestinationAddImage(dest,c.makeImage()!,nil)
precondition(CGImageDestinationFinalize(dest))
