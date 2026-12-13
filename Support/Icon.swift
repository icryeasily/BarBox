import CoreGraphics
import Foundation
import ImageIO

func color(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat,_ a:CGFloat=1)->CGColor {
    CGColor(srgbRed:r/255,green:g/255,blue:b/255,alpha:a)
}
let dir = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
let rgb = CGColorSpace(name:CGColorSpace.sRGB)!
func render(_ pixels:Int,_ url:URL) {
    let c = CGContext(data:nil,width:pixels,height:pixels,bitsPerComponent:8,bytesPerRow:0,
                      space:rgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x:CGFloat(pixels)/1024,y:CGFloat(pixels)/1024)
    func rounded(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat)->CGPath {
        CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil)
    }
    func fill(_ shape:CGPath, _ color:CGColor) {
        c.addPath(shape); c.setFillColor(color); c.fillPath()
    }
    func glass(_ shape:CGPath,_ colors:[CGColor],_ width:CGFloat=5) {
        let b = shape.boundingBox
        c.saveGState()
        c.setShadow(offset:.init(width:0,height:-12),blur:23,color:color(8,21,91,0.32))
        fill(shape,colors[0]); c.restoreGState()
        c.saveGState()
        c.addPath(shape); c.clip()
        let ramp = CGGradient(colorsSpace:rgb,colors:colors as CFArray,locations:nil)!
        c.drawLinearGradient(ramp,start:.init(x:b.midX-b.width*0.18,y:b.maxY),
            end:.init(x:b.midX+b.width*0.18,y:b.minY),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        c.restoreGState()
        c.addPath(shape); c.setLineWidth(width); c.setStrokeColor(color(255,255,255,0.7)); c.strokePath()
    }
    glass(rounded(100,100,824,824,192),[color(97,188,255),color(37,100,252),color(57,42,213),color(29,14,135)],3)
    let back = CGMutablePath()
    back.move(to:.init(x:214,y:360)); back.addLine(to:.init(x:214,y:673))
    back.addQuadCurve(to:.init(x:278,y:737),control:.init(x:214,y:737))
    back.addLine(to:.init(x:403,y:737))
    back.addCurve(to:.init(x:518,y:675),control1:.init(x:460,y:737),control2:.init(x:456,y:675))
    back.addLine(to:.init(x:746,y:675)); back.addQuadCurve(to:.init(x:802,y:619),control:.init(x:802,y:675))
    back.addLine(to:.init(x:802,y:360)); back.closeSubpath()
    glass(back,[color(246,253,255),color(117,192,255)])
    fill(rounded(243,350,527,270,43),color(44,119,216))
    glass(rounded(209,285,596,304,67),[color(255,255,255),color(221,246,255),color(150,205,255)],6)
    glass(CGPath(ellipseIn:.init(x:574,y:446,width:274,height:274),transform:nil),
          [color(95,209,255),color(19,113,255),color(35,60,220)],10)
    fill(rounded(630,564,162,38,19),color(255,255,255))
    fill(rounded(692,502,38,162,19),color(255,255,255))
    let dest = CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(dest,c.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(dest))
}
for size in [16,32,128,256,512] {
    for s in 1...2 {
        let n = "icon_\(size)x\(size)" + (s==2 ? "@2x" : "") + ".png"
        render(size*s,dir.appendingPathComponent(n))
    }
}

// ICNS encodes big-endian block lengths including the header. Each entry here is a PNG.
func segment(_ code: String, _ bytes:Data) -> Data {
    var length = UInt32(bytes.count + 8).bigEndian
    var data = Data(code.utf8)
    withUnsafeBytes(of: &length) { data.append(contentsOf:$0) }
    data.append(bytes)
    return data
}
let entries = [("icp4",16,1), ("ic11",16,2), ("icp5",32,1), ("ic12",32,2),
               ("ic07",128,1), ("ic13",128,2), ("ic08",256,1), ("ic14",256,2),
               ("ic09",512,1), ("ic10",512,2)]
var payload = Data()
for (tag,size,scale) in entries {
    let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
    let bytes = try Data(contentsOf:dir.appendingPathComponent(name))
    payload.append(segment(tag,bytes))
}
try segment("icns",payload).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
