import SwiftUI

// A deterministic sky. Only redraw on a size change, never on a timer.
struct Orbit: View, Equatable {
    static func == (lhs:Orbit,rhs:Orbit) -> Bool {true}

    private func render(_ ctx: inout GraphicsContext, _ size:CGSize) {
        ctx.translateBy(x:size.width * 0.5,y:size.height * 0.53)
        let scale = min(size.height / 210,1.2)
        ctx.scaleBy(x:scale,y:scale)
        let w = max(330,size.width / scale * 0.5)
        func circle(_ p:CGPoint,_ r:CGFloat) -> Path {
            Path(ellipseIn:CGRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2))
        }
        func halo(_ p:CGPoint,_ r:CGFloat,_ tint:Color,_ alpha:Double) {
            let colors = Gradient(colors:[tint.opacity(alpha),tint.opacity(0.35*alpha),tint.opacity(0)])
            ctx.fill(circle(p,r),with:.radialGradient(colors,center:p,startRadius:0,endRadius:r))
        }
        let turquoise=Color(rgb:0x44eecf), blue=Color(rgb:0x729eff), violet=Color(rgb:0xab92fe)
        var seed: UInt64 = 8936271
        func random() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1
            return CGFloat(seed >> 32) / 4294967296.0
        }
        ctx.scaleBy(x:2.75,y:1)
        halo(.init(x:-47,y:0),106,turquoise,0.095)
        halo(.init(x:63,y:0),99,violet,0.09)
        ctx.scaleBy(x:1/2.75,y:1)
        for i in 0..<260 {
            let p = CGPoint(x:w*(random()*2-1),y:random()*178-94)
            let strength = (1-abs(p.y)/102)*(0.14+0.75*random())
            let c = i%8 == 0 ? Color.peach : (i%3 == 0 ? .sea:.bright)
            let r = (i%14 == 0 ? 1.0 : 0.26) + 0.52*random()
            ctx.fill(circle(p,r),with:.color(c.opacity(strength)))
            if r>1 {halo(p,7,c,strength*0.35)}
        }
        let a=CGPoint(x:-w,y:0), b=CGPoint(x:w,y:0)
        let tint = Gradient(stops:[
            .init(color:turquoise.opacity(0.16),location:0),
            .init(color:turquoise,location:0.22),
            .init(color:Color(rgb:0x8ae4fe).opacity(0.2),location:0.48),
            .init(color:blue.opacity(0.4),location:0.6),
            .init(color:violet,location:0.78),
            .init(color:blue.opacity(0.25),location:1)
        ])
        // Fine, intersecting strands with two offset ridgelines.
        for j in 0..<2 {
            for i in 0...55 {
                let t=CGFloat(i)/55
                let f=CGFloat(j)
                var path = Path()
                path.move(to:.init(x:-w,y:35-65*t-30*f))
                path.addCurve(to:.init(x:-w*0.46,y: -28+63*t+24*f),
                              control1:.init(x:-w*0.78,y:-47+30*t-18*f),
                              control2:.init(x:-w*0.7,y:-62+125*t+25*f))
                path.addCurve(to:.init(x:w*0.46,y:-15+46*t-26*f),
                              control1:.init(x:-w*0.14,y:27-28*t+35*f),
                              control2:.init(x:w*0.11,y:45-81*t+15*f))
                path.addCurve(to:.init(x:w,y:17-12*t+41*f),
                              control1:.init(x:w*0.73,y:-65+102*t-20*f),
                              control2:.init(x:w*0.73,y:50-61*t-19*f))
                ctx.opacity = (0.024 + 0.17*pow(1-t,3)) * (1-0.58*f)
                ctx.stroke(path,with:.linearGradient(tint,startPoint:a,endPoint:b),lineWidth:0.72)
                if i%4 == 0 {
                    ctx.opacity *= 0.6
                    ctx.drawLayer { layer in
                        layer.addFilter(.blur(radius:7))
                        layer.stroke(path,with:.linearGradient(tint,startPoint:a,endPoint:b),lineWidth:4)
                    }
                }
            }
        }
        ctx.opacity=1
        func sparkle(_ p:CGPoint,_ r:CGFloat,_ ratio:CGFloat) -> Path {
            var path=Path()
            path.move(to:.init(x:0,y:-r))
            for _ in 0..<4 {
                path.addCurve(to:.init(x:r,y:0),control1:.init(x:r*0.12,y:-r*0.24),control2:.init(x:r*0.25,y:-r*0.12))
                path=path.applying(CGAffineTransform(rotationAngle:-.pi/2))
            }
            return path.applying(.init(a:ratio,b:0,c:0,d:1,tx:p.x,ty:p.y))
        }
        for p in [CGPoint(x:-181,y:-63),CGPoint(x:-108,y:27),CGPoint(x:185,y:25),CGPoint(x:118,y:-56)] {
            halo(p,12,.sea,0.23)
            ctx.fill(sparkle(p,4.6,0.85),with:.color(.bright.opacity(0.83)))
        }
        halo(.zero,96,turquoise,0.2)
        halo(.zero,55,turquoise,0.25)
        let angle = -0.38
        ctx.rotate(by:.radians(angle))
        for (radius,h,strength) in [(118.0,39.0,0.15),(88,29,0.44),(58,21,1.0)] {
            let ellipse = Path(ellipseIn:.init(x:-radius,y:-h,width:2*radius,height:2*h))
            let ring=Gradient(colors:[.sea.opacity(0.62),.bright,.sea.opacity(0.25),.bright.opacity(0.72),.sea])
            ctx.opacity = strength
            ctx.stroke(ellipse,with:.linearGradient(ring,startPoint:.init(x:-radius,y:20),endPoint:.init(x:radius,y:-20)),
                       style:StrokeStyle(lineWidth:radius==58 ? 1.7:0.8,dash:radius==118 ? [2,5]:[]))
        }
        let planet=CGPoint(x:53,y:-8.5)
        halo(planet,22,.peach,0.52)
        ctx.fill(circle(planet,6.7),with:.radialGradient(Gradient(colors:[.white,.peach,Color(rgb:0xfb8552)]),
                                                          center:.init(x:51,y:-12),startRadius:0,endRadius:10))
        halo(.init(x:-80,y:12),10,.sea,0.5)
        ctx.fill(circle(.init(x:-80,y:12),2.5),with:.color(.sea))
        ctx.fill(circle(.init(x:32,y:27),1.8),with:.color(.lilac))
        ctx.rotate(by:.radians(-angle))
        let mark=sparkle(.zero,46,0.81)
        let fill=Gradient(colors:[.white,Color(rgb:0xccfff6),.sea,Color(rgb:0x1ec6ac)])
        ctx.addFilter(.shadow(color:.sea.opacity(0.53),radius:11))
        ctx.fill(mark,with:.linearGradient(fill,startPoint:.init(x:-12,y:-29),endPoint:.init(x:6,y:35)))
        ctx.stroke(mark,with:.color(.white.opacity(0.65)),lineWidth:0.65)
    }
    var body: some View {
        Canvas(opaque:false,colorMode:.nonLinear,rendersAsynchronously:false,renderer:render)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
