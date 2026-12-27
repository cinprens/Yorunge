// swift Art/Icon.swift build
// iconutil -c icns build/Yorunge.iconset -o Art/Yorunge.icns
import AppKit

let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
func ink(_ value: Int, _ alpha: CGFloat = 1) -> CGColor {
    let components = [16, 8, 0].map { CGFloat((value >> $0) & 255) / 255 } + [alpha]
    return CGColor(colorSpace: rgb, components: components)!
}

func render(_ side: Int) throws -> Data {
    let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                        space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(side)/1024, y: CGFloat(side)/1024)
    let center = CGPoint(x: 512, y: 512)
    func dot(_ p: CGPoint, _ r: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: p.x-r, y: p.y-r, width: 2*r, height: 2*r), transform: nil)
    }
    func wash(_ path: CGPath, _ colors: [CGColor], _ from: CGPoint, _ to: CGPoint) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let g = CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: nil)!
        ctx.drawLinearGradient(g, start: from, end: to,
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }
    func light(_ p: CGPoint, _ r: CGFloat, _ color: Int, _ a: CGFloat) {
        let g = CGGradient(colorsSpace: rgb, colors: [ink(color,a),ink(color,a * 0.36),ink(color,0)] as CFArray,
                           locations: [0, 0.45, 1])!
        ctx.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
    }
    func line(_ path: CGPath, _ width: CGFloat, _ color: CGColor) {
        ctx.addPath(path)
        ctx.setLineWidth(width)
        ctx.setStrokeColor(color)
        ctx.strokePath()
    }
    let bounds = CGRect(x: 100, y: 100, width: 824, height: 824)
    let plate = CGPath(roundedRect: bounds, cornerWidth: 188, cornerHeight: 188, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0,height: -11), blur: 22, color: ink(0x020511, 0.35))
    ctx.setFillColor(ink(0x0d1a2a))
    ctx.addPath(plate)
    ctx.fillPath()
    ctx.restoreGState()
    wash(plate,[ink(0x24374d), ink(0x10192b), ink(0x080e1d)],CGPoint(x:310,y:930),CGPoint(x:703,y:105))
    ctx.addPath(plate)
    ctx.clip()
    light(CGPoint(x:420, y:573), 418, 0x338fa0, 0.22)
    light(CGPoint(x:776, y:211), 386, 0x2d4670, 0.21)
    light(CGPoint(x:170,y:928), 372, 0x52b2bb, 0.12)
    line(plate,9,ink(0xb2efff,0.13))
    line(plate,3,ink(0xdff8ff,0.22))
    let a = CGFloat.pi/6.1
    let x = CGAffineTransform(translationX: 512, y: 513).rotated(by: a)
    let orbit = CGPath(ellipseIn: CGRect(x:-357,y:-182,width:714,height:364),transform:nil)
    let width: CGFloat = side <= 32 ? 39 : 29
    let ring = orbit.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
    ctx.saveGState()
    ctx.concatenate(x)
    wash(ring,[ink(0x5a97ac),ink(0x9bd8dc),ink(0x508ea8)],CGPoint(x:-364,y:-50),CGPoint(x:363,y:54))
    ctx.restoreGState()
    light(center,303,0x3af2bc,0.33)
    let star = CGMutablePath()
    star.move(to:CGPoint(x:497, y:790))
    star.addQuadCurve(to:CGPoint(x:527,y:790),control:CGPoint(x:512,y:853))
    star.addCurve(to:CGPoint(x:719,y:540),control1:CGPoint(x:566,y:611),control2:CGPoint(x:577,y:587))
    star.addQuadCurve(to:CGPoint(x:719,y:506),control:CGPoint(x:761,y:523))
    star.addCurve(to:CGPoint(x:527,y:256),control1:CGPoint(x:577,y:459),control2:CGPoint(x:566,y:435))
    star.addQuadCurve(to:CGPoint(x:497,y:256),control:CGPoint(x:512,y:193))
    star.addCurve(to:CGPoint(x:305,y:506),control1:CGPoint(x:458,y:435),control2:CGPoint(x:447,y:459))
    star.addQuadCurve(to:CGPoint(x:305,y:540),control:CGPoint(x:263,y:523))
    star.addCurve(to:CGPoint(x:497,y:790),control1:CGPoint(x:447,y:587),control2:CGPoint(x:458,y:611))
    star.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset:.zero,blur:42,color:ink(0x2de7b8,0.5))
    ctx.setFillColor(ink(0x45e5bc))
    ctx.addPath(star)
    ctx.fillPath()
    ctx.restoreGState()
    wash(star,[ink(0xedfff8),ink(0x9dffe0),ink(0x4ff1be),ink(0x1dbfa8)],
         CGPoint(x:402,y:748),CGPoint(x:584,y:255))
    line(star,2.8,ink(0xe5fffa,0.44))
    ctx.saveGState()
    ctx.concatenate(x)
    ctx.clip(to:CGRect(x:-394,y:-215,width:788,height:215))
    if side > 24 {
        ctx.saveGState()
        ctx.clip(to:CGRect(x:-225,y:-240,width:450,height:240))
        ctx.setShadow(offset:CGSize(width:0,height:-8),blur:9,color:ink(0x001f32,0.62))
        ctx.setFillColor(ink(0x3c7c93))
        ctx.addPath(ring)
        ctx.fillPath()
        ctx.restoreGState()
    }
    wash(ring,[ink(0x5a97ac),ink(0xbafaf0),ink(0xeffffe),ink(0x508ea8)],
         CGPoint(x:-354,y:-57),CGPoint(x:345,y:34))
    ctx.restoreGState()
    let satellite = CGPoint(x:357 * cos(0.57), y:182 * sin(0.57)).applying(x)
    light(satellite,109,0xff945f,0.33)
    let radius: CGFloat = side <= 32 ? 55 : 45
    let moon = dot(satellite, radius)
    wash(moon,[ink(0xffedcd),ink(0xffb385),ink(0xf27e68)],
         CGPoint(x:satellite.x-12,y:satellite.y+radius),CGPoint(x:satellite.x+24,y:satellite.y-radius))
    let img = ctx.makeImage()!
    return NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!
}

let temp = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let iconset = temp.appendingPathComponent("Yorunge.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for dim in [16,32,128,256,512] {
    for scale in [1,2] {
        let suffix = scale == 1 ? "" : "@2x"
        let data = try render(dim*scale)
        try data.write(to: iconset.appendingPathComponent("icon_\(dim)x\(dim)\(suffix).png"))
        if dim*scale == 512 { try data.write(to: temp.appendingPathComponent("icon.png")) }
    }
}
