import SwiftUI

// Geometry is shared by the marks, axis labels and pointer hit testing. The
// canvas contains only paths so the same view exports cleanly via ImageRenderer.
private struct PlotLayout {
    let box: CGRect
    let floorValue: Double
    let step: Double
    let intervals: Int
    let ticks: [String]
    let firstX, pitch: CGFloat
    let labels: [Int]
    let labelWidth: CGFloat

    init(_ spec:VisualSpec, line:Bool, size:CGSize) {
        let values = spec.series.flatMap(\.values)
        var low = values.min() ?? 0, high = values.max() ?? 0
        if !line {
            // A column's length always represents the distance from zero.
            low = min(low,0)
            high = max(high,0)
        }
        if low == high {
            let margin = high == 0 ? 1 : abs(high) * 0.12
            high += margin
            if line {low -= margin}
        }
        let raw = (high - low) / 4
        let power = pow(10.0, floor(log10(raw)))
        let factor = [1.0,2.0,2.5,5.0,10.0].min { abs($0 - raw/power) < abs($1 - raw/power) } ?? 1
        let spacing = max(power * factor,low.ulp,high.ulp)
        let lower = floor(low/spacing + 1e-9)
        let upper = ceil(high/spacing - 1e-9)
        intervals = max(1,min(10,Int(upper - lower)))
        floorValue = lower
        step = spacing

        // Reserve space for localized tick text, including negatives.
        let places = min(21,max(0,Int(ceil(-log10(spacing)))+1))
        ticks = (0...intervals).map { i in
            let value = (lower + Double(i)) * spacing
            return value.formatted(.number.locale(Locale(identifier:"tr_TR")).precision(.fractionLength(0...places)))
        }
        let longest = ticks.map(\.count).max() ?? 1
        let gutter = CGFloat(min(156,max(26,longest * 7 + 12)))
        let plot = CGRect(x:gutter,y:19,width:max(1,size.width-gutter-8),height:max(1,size.height-60))
        box = plot
        let count = spec.labels.count
        let inset = line && count > 1 ? min(23,plot.width / CGFloat(count * 2)) : plot.width / CGFloat(count * 2)
        firstX = plot.minX + inset
        let dx = count > 1 ? (plot.width - 2 * inset) / CGFloat(count-1) : plot.width
        pitch = dx
        let longestLabel = spec.labels.map(\.count).max() ?? 1
        let target = CGFloat(min(118,max(43,longestLabel * 7 + 10)))
        let stride = max(1,Int(ceil(target/dx)))
        let divisions = max(1,(count-1) / stride)
        labels = count == 1 ? [0] : (0...divisions).map { Int((Double($0 * (count-1))/Double(divisions)).rounded()) }
        labelWidth = count == 1 ? plot.width : max(1,min(160,dx * CGFloat(max(1,(count-1)/divisions)) - 6))
    }

    func caption(_ i:Int) -> (width:CGFloat, center:CGFloat) {
        // Confine every caption to its own slot. In particular, the first and
        // last cannot slide over a neighbor when their labels are very long.
        let left = max(box.minX-7,x(i)-labelWidth/2)
        let right = min(box.maxX+6,x(i)+labelWidth/2)
        return (right-left,(left+right)/2)
    }

    func x(_ index:Int) -> CGFloat {firstX + CGFloat(index)*pitch}
    func y(_ value:Double) -> CGFloat {
        box.maxY - box.height * CGFloat((value / step - floorValue) / Double(intervals))
    }
    func index(_ location:CGPoint, count:Int) -> Int? {
        guard location.x >= box.minX - 6 else {return nil}
        return min(count-1,max(0,Int(((location.x - firstX)/pitch).rounded())))
    }
}

struct PlotDiagram:View {
    let spec: VisualSpec
    let kind: VisualKind
    let expanded: Bool
    @State private var hover: Int?
    @State private var pinned: Int?

    private static let colors: [Color] = [
        .sea,.lilac,.peach,Color(rgb:0x78bbff),Color(rgb:0xf893b0),
        Color(rgb:0xf5db7e),Color(rgb:0x48bcc7),Color(rgb:0xe6a1ef)
    ]
    private var selected: Int? {
        guard let i = pinned ?? hover, spec.labels.indices.contains(i) else {return nil}
        return i
    }
    private var fontSize: CGFloat {expanded ? 13 : 12}
    private func number(_ value:Double) -> String {
        if value != 0 && abs(value) < 0.001 {
            return value.formatted(.number.locale(Locale(identifier:"tr_TR")).precision(.significantDigits(1...8)))
        }
        return VisualSpec.number(value)
    }
    private func select(_ i:Int?) {pinned = pinned == i ? nil : i}
    private func shift(_ delta:Int) {
        let last = spec.labels.count - 1
        pinned = min(last,max(0,(selected ?? (delta > 0 ? -1 : last+1)) + delta))
    }
    private func summary(_ index:Int) -> String {
        let values = spec.series.map { $0.name + " " + number($0.values[index]) + " " + spec.unit }
        return ([spec.labels[index]] + values).joined(separator:", ")
    }

    var body: some View {
        if let first = spec.series.first, !spec.labels.isEmpty {
            Group {
                if kind == .donut {ring(first)}
                else {cartesian}
            }
            .font(.system(size:fontSize))
            .foregroundStyle(Color.bright)
            .focusable().focusEffectDisabled()
            .onKeyPress(.leftArrow) {shift(-1);return .handled}
            .onKeyPress(.rightArrow) {shift(1);return .handled}
            .onKeyPress(.escape) {
                guard pinned != nil else {return .ignored}
                pinned = nil
                return .handled
            }
            .accessibilityElement(children:.ignore)
            .accessibilityLabel(kind == .donut ? "Halka grafiği" : kind == .line ? "Çizgi grafiği" : "Sütun grafiği")
            .accessibilityValue(summary(selected ?? 0))
            .accessibilityAdjustableAction {direction in shift(direction == .increment ? 1 : -1)}
            .onChange(of:kind) {_,_ in hover=nil; pinned=nil}
        }
    }

    private var cartesian:some View {
        VStack(spacing:10) {
            HStack(spacing:16) {
                ForEach(spec.series.indices,id:\.self) { i in
                    HStack(spacing:7) {
                        Circle().fill(Self.colors[i]).frame(width:8,height:8)
                        Text(verbatim:spec.series[i].name).lineLimit(1).truncationMode(.middle)
                    }.help(spec.series[i].name)
                }
                Spacer(minLength:0)
                if !spec.unit.isEmpty {
                    Text(verbatim:spec.unit).lineLimit(1).foregroundStyle(Color.faint).layoutPriority(1)
                }
            }.fontWeight(.medium)
            GeometryReader { proxy in
                let g = PlotLayout(spec,line:kind == .line,size:proxy.size)
                ZStack(alignment:.topLeading) {
                    Canvas { context,_ in
                        grid(&context,g)
                        if kind == .line {lines(&context,g)}
                        else {bars(&context,g)}
                    }
                    axes(g)
                    if let index = selected {tooltip(index,g)}
                }
                .contentShape(Rectangle())
                .onContinuousHover {phase in
                    switch phase {
                    case .active(let point): hover = g.index(point,count:spec.labels.count)
                    case .ended: hover = nil
                    }
                }
                .onTapGesture(coordinateSpace:.local) {point in select(g.index(point,count:spec.labels.count))}
            }.frame(height:expanded ? 330 : 238)
        }
    }

    @ViewBuilder private func axes(_ g:PlotLayout) -> some View {
        ForEach(0...g.intervals,id:\.self) { i in
            let value = (g.floorValue+Double(i)) * g.step
            Text(verbatim:g.ticks[i])
                .font(.system(size:fontSize-1).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.72)
                .foregroundStyle(value == 0 ? Color.bright : Color.faint)
                .frame(width:g.box.minX-10,alignment:.trailing).position(x:(g.box.minX-10)/2,y:g.y(value))
        }
        ForEach(g.labels,id:\.self) {i in
            let caption = g.caption(i)
            let width = min(caption.width,CGFloat(spec.labels[i].count*8+6))
            let shift = (caption.width-width)/2
            let center = min(max(g.x(i),caption.center-shift),caption.center+shift)
            Text(verbatim:spec.labels[i]).font(.system(size:fontSize-1))
                .lineLimit(1).truncationMode(.middle).foregroundStyle(selected == i ? Color.sea : Color.faint)
                .frame(width:width).position(x:center,y:g.box.maxY+31)
        }
        if spec.series.count == 1, spec.labels.count <= 10 {
            ForEach(spec.labels.indices,id:\.self) { i in
                let values = spec.series[0].values
                let value = values[i], name = number(value)
                let width = CGFloat(name.count)*7.5
                let x = g.x(i)
                let valley = value < values[max(0,i-1)] || value < values[min(values.count-1,i+1)]
                let above = kind == .bar ? value >= 0 : !valley
                if width < min(g.pitch-3,kind == .line ? 40:105) && x + width/2 < g.box.maxX+8 && x - width/2 > g.box.minX-9 {
                    Text(verbatim:name).font(.system(size:fontSize-1,weight:.medium).monospacedDigit())
                        .lineLimit(1).fixedSize().foregroundStyle(Color.bright)
                        .shadow(color:Color.ink,radius:2)
                        .position(x:x,y:g.y(value)+(above ? -13 : 13))
                }
            }
        }
    }

    private func grid(_ context:inout GraphicsContext, _ g:PlotLayout) {
        for i in 0...g.intervals {
            let value = (g.floorValue+Double(i)) * g.step
            let y = g.y(value)
            let path = Path {p in
                p.move(to:CGPoint(x:g.box.minX,y:y))
                p.addLine(to:CGPoint(x:g.box.maxX,y:y))
            }
            context.stroke(path,with:.color(.white.opacity(value == 0 ? 0.23:0.10)),
                           style:StrokeStyle(lineWidth:1,dash:value == 0 ? [] : [3,4]))
        }
        if let selected {
            let x = g.x(selected)
            let guide = Path {p in
                p.move(to:CGPoint(x:x,y:g.box.minY))
                p.addLine(to:CGPoint(x:x,y:g.box.maxY))
            }
            context.stroke(guide,with:.color(.bright.opacity(0.5)),style:StrokeStyle(lineWidth:1,dash:[3,4]))
        }
    }

    private func bars(_ context:inout GraphicsContext, _ g:PlotLayout) {
        let count = CGFloat(spec.series.count)
        let group = min(60*count,g.pitch*(g.pitch < 24 ? 0.84:0.70))
        let gap = min(5, group/count*0.12)
        let width = (group - (count-1)*gap)/count
        let baseline = g.y(0)
        for (j,series) in spec.series.enumerated() {
            let color = Self.colors[j]
            for (i,value) in series.values.enumerated() where value != 0 {
                let edge = g.y(value), height = abs(edge-baseline)
                let x = g.x(i)-group/2+CGFloat(j)*(width+gap)
                let box = CGRect(x:x,y:min(edge,baseline),width:width,height:height)
                let radius = min(5,width/3,height/2)
                let top:CGFloat = value > 0 ? radius : 0, bottom:CGFloat = value < 0 ? radius : 0
                let shape = UnevenRoundedRectangle(topLeadingRadius:top,bottomLeadingRadius:bottom,
                                                   bottomTrailingRadius:bottom,topTrailingRadius:top)
                let tint = color.opacity(selected == nil || selected == i ? 1 : 0.46)
                context.fill(shape.path(in:box),with:.linearGradient(Gradient(colors:[tint,tint.opacity(0.56)]),
                             startPoint:CGPoint(x:x,y:edge),endPoint:CGPoint(x:x,y:baseline)))
            }
        }
    }

    private func lines(_ context:inout GraphicsContext, _ g:PlotLayout) {
        for (j,series) in spec.series.enumerated() {
            let points = series.values.enumerated().map { CGPoint(x:g.x($0.offset),y:g.y($0.element)) }
            let tint = Self.colors[j]
            let trace = Path { $0.addLines(points) }
            if spec.series.count == 1, points.count > 1 {
                var area = trace
                let baseline = min(g.box.maxY,max(g.box.minY,g.y(0)))
                area.addLine(to:CGPoint(x:points.last!.x,y:baseline))
                area.addLine(to:CGPoint(x:points[0].x,y:baseline))
                area.closeSubpath()
                context.fill(area,with:.linearGradient(Gradient(colors:[tint.opacity(0.22),tint.opacity(0.01)]),
                             startPoint:CGPoint(x:0,y:g.box.minY),endPoint:CGPoint(x:0,y:g.box.maxY)))
            }
            context.stroke(trace,with:.color(tint),style:StrokeStyle(lineWidth:2.4,lineCap:.round,lineJoin:.round))
            for (i,point) in points.enumerated() {
                let r:CGFloat = selected == i ? 5 : points.count > 18 ? 2.6 : 3.6
                let dot = Path(ellipseIn:CGRect(x:point.x-r,y:point.y-r,width:r*2,height:r*2))
                context.fill(dot,with:.color(selected == i ? tint : Color.ink))
                context.stroke(dot,with:.color(selected == i ? Color.bright : tint),lineWidth:1.8)
            }
        }
    }

    private func tooltip(_ i:Int, _ g:PlotLayout) -> some View {
        let space = max(g.x(i)-g.box.minX,g.box.maxX-g.x(i))
        let preferredGap = kind == .bar ? min(72,g.pitch*0.35+8):14
        let gap = min(preferredGap,max(12,space-200))
        let width = max(80,min(255,space-gap))
        let x = g.x(i) > g.box.midX ? g.x(i)-width-gap : g.x(i)+gap
        return VStack(alignment:.leading,spacing:8) {
            HStack(spacing:6) {
                if pinned != nil {Image(systemName:"pin.fill").font(.caption).foregroundStyle(Color.sea)}
                Text(verbatim:spec.labels[i]).fontWeight(.semibold).lineLimit(2)
                Spacer(minLength:0)
            }
            ForEach(spec.series.indices,id:\.self) {j in
                HStack(spacing:7) {
                    Circle().fill(Self.colors[j]).frame(width:7,height:7)
                    Text(verbatim:spec.series[j].name).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.faint)
                    Spacer(minLength:1)
                    Text(verbatim:number(spec.series[j].values[i])).monospacedDigit()
                        .fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                }
            }
        }
        .padding(12).frame(width:width)
        .background(Color.rail,in:RoundedRectangle(cornerRadius:12))
        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Color.white.opacity(0.16)))
        .shadow(color:.black.opacity(0.24),radius:10,y:5)
        .offset(x:x,y:g.box.minY+3).allowsHitTesting(false)
    }

    private func ring(_ series:VisualSeries) -> some View {
        let total = series.values.reduce(0,+)
        let shares = series.values.map { $0 / total }
        let height = max(expanded ? 282 : 218,CGFloat(shares.count)*(expanded ? 36 : 30))
        return GeometryReader {proxy in
            let size = min(proxy.size.width * 0.43,height)
            HStack(spacing:expanded ? 36 : 22) {
                ZStack {
                    Canvas {context,_ in
                        var start = -Double.pi/2
                        for (i,fraction) in shares.enumerated() where fraction > 0 {
                            let end = start + fraction * 2 * .pi
                            let center = CGPoint(x:size/2,y:size/2)
                            let radius = size/2 - (selected == i ? 2 : 8)
                            let inner = size * 0.32
                            let gap = min((end-start)*0.10,2.1/inner)
                            let path = Path { p in
                                p.addArc(center:center,radius:radius,startAngle:.radians(start+gap/2),
                                         endAngle:.radians(end-gap/2),clockwise:false)
                                p.addArc(center:center,radius:inner,startAngle:.radians(end-gap/2),
                                         endAngle:.radians(start+gap/2),clockwise:true)
                                p.closeSubpath()
                            }
                            let tint = Self.colors[i].opacity(selected == nil || selected == i ? 1 : 0.45)
                            context.fill(path,with:.linearGradient(Gradient(colors:[tint,tint.opacity(0.78)]),
                                         startPoint:.zero,endPoint:CGPoint(x:size,y:size)))
                            start = end
                        }
                    }
                    VStack(spacing:5) {
                        Text(verbatim:selected.map {spec.labels[$0]} ?? "Toplam").lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(Color.faint)
                        let value = selected.map {series.values[$0]} ?? total
                        Text(verbatim:centerText(value))
                            .font(.system(size:expanded ? 30 : 26,weight:.semibold,design:.rounded))
                            .lineLimit(1).minimumScaleFactor(0.45).help(number(value))
                        if !spec.unit.isEmpty {
                            Text(verbatim:spec.unit).foregroundStyle(Color.faint).lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }.frame(width:size*0.53)
                }
                .frame(width:size,height:size).contentShape(Rectangle())
                .onContinuousHover {phase in
                    switch phase {
                    case .active(let point):hover = sector(point,size,shares)
                    case .ended:hover = nil
                    }
                }
                .onTapGesture(coordinateSpace:.local) {point in select(sector(point,size,shares))}
                VStack(spacing:2) {
                    ForEach(shares.indices,id:\.self) {i in
                        Button {select(i)} label:{
                            HStack(spacing:8) {
                                Circle().fill(Self.colors[i]).frame(width:9,height:9)
                                Text(verbatim:spec.labels[i]).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength:0)
                                Text(verbatim:number(series.values[i])).monospacedDigit().fontWeight(.medium)
                                    .lineLimit(1).minimumScaleFactor(0.65).layoutPriority(1)
                                Text(verbatim:shareText(shares[i])).monospacedDigit().foregroundStyle(Color.faint)
                                    .lineLimit(1).frame(width:expanded ? 62 : 52,alignment:.trailing)
                            }
                            .padding(.horizontal,8).frame(height:expanded ? 34 : 28).contentShape(Rectangle())
                            .background(Self.colors[i].opacity(selected == i ? 0.10:0),in:RoundedRectangle(cornerRadius:8))
                        }
                        .buttonStyle(.plain).help(summary(i))
                        .onHover {inside in
                            if inside {hover=i} else if hover == i {hover=nil}
                        }
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.frame(height:height)
    }

    private func shareText(_ share:Double) -> String {
        if share > 0 && share < 0.0005 {return "<%0,1"}
        return "%" + VisualSpec.number((share * 1000).rounded()/10)
    }

    private func centerText(_ value:Double) -> String {
        let text = number(value)
        guard text.count > 13 else {return text}
        let short = value.formatted(.number.locale(Locale(identifier:"tr_TR")).notation(.compactName).precision(.significantDigits(1...4)))
        return "≈" + short
    }

    private func sector(_ point:CGPoint, _ size:CGFloat, _ parts:[Double]) -> Int? {
        let x = point.x-size/2, y = point.y-size/2
        guard (size*0.32...size/2).contains(hypot(x,y)) else {return nil}
        let angle = atan2(y,x) / (2 * .pi) + 0.25
        var fraction = angle < 0 ? angle + 1 : angle
        for (i,share) in parts.enumerated() {
            if fraction < share {return i}
            fraction -= share
        }
        return nil
    }
}
