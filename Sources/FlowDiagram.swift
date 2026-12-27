import SwiftUI

/// Remove DFS back edges only for ranking. The original directed edges are
/// retained, including returns and self-loops, in both the diagram and list.
private struct FlowMap {
    var layer: [Int]
    var column: [CGFloat]
    var across: [Int]
    var lanes = [Int]()
    var inlineLabels = [Int]()
    var rows = 1
    var snake = false
    var useList = false
    var card: CGFloat
    var gap: CGFloat
    var pad: CGFloat { lanes.isEmpty ? 4 : 25 }
    var height: CGFloat { 2 * pad + CGFloat(rows) * card + CGFloat(rows - 1) * gap }

    init(_ spec: VisualSpec, expanded: Bool) {
        let n = spec.nodes.count
        card = expanded ? 54 : 48
        gap = expanded ? 39 : 32
        layer = Array(repeating: 0, count: n)
        column = Array(repeating: 0.5, count: n)
        across = Array(repeating: 1, count: n)
        var outgoing = Array(repeating: [Int](), count: n)
        var incoming = outgoing
        for pair in spec.edges {
            outgoing[pair[0]].append(pair[1])
            incoming[pair[1]].append(pair[0])
        }
        var visited = Set<Int>(), stack = Set<Int>(), order = [Int]()
        var forward = Array(repeating: [Int](), count: n)
        func visit(_ i: Int) {
            guard visited.insert(i).inserted else { return }
            stack.insert(i)
            for j in outgoing[i] where !stack.contains(j) {
                forward[i].append(j)
                visit(j)
            }
            stack.remove(i)
            order.append(i)
        }
        for i in incoming.indices where incoming[i].isEmpty { visit(i) }
        for i in incoming.indices { visit(i) }
        for i in order.reversed() {
            for j in forward[i] { layer[j] = max(layer[j], layer[i] + 1) }
        }
        rows = (layer.max() ?? 0) + 1
        let longest = spec.nodes.map(\.count).max() ?? 0
        // Fold a simple chain across the available space, preserving direction.
        snake = rows == n && spec.edges.count == n - 1 &&
            (spec.edgeLabels.allSatisfy(\.isEmpty) || n > 6)
        if snake {
            let width = n == 2 || n == 4 || longest > 30 ? 2 : 3
            for i in layer.indices {
                let slot = layer[i] % width
                layer[i] /= width
                let place = layer[i].isMultiple(of: 2) ? slot : width - slot - 1
                column[i] = (CGFloat(place) + 0.5) / CGFloat(width)
                across[i] = width
            }
            rows = (n + width - 1) / width
        } else {
            // Order a layer by the center of its parents to reduce crossings.
            for row in 0..<rows {
                func center(_ i: Int) -> CGFloat {
                    let parents = incoming[i].filter { layer[$0] < row }
                    return parents.isEmpty ? 0.5 : parents.reduce(0) { $0 + column[$1] } / CGFloat(parents.count)
                }
                let group = layer.indices.filter { layer[$0] == row }.sorted { center($0) < center($1) }
                for (slot, i) in group.enumerated() {
                    column[i] = (CGFloat(slot) + 0.5) / CGFloat(group.count)
                    across[i] = group.count
                }
            }
            for (k, edge) in spec.edges.enumerated() where layer[edge[1]] != layer[edge[0]] + 1 {
                lanes.append(k)
            }
            // Only put captions on a connector if there is clear space around
            // its midpoint. The remaining labels are shown beside their endpoints.
            func middle(_ pair: [Int]) -> CGFloat { (column[pair[0]] + column[pair[1]]) / 2 }
            for (k, label) in spec.edgeLabels.enumerated() where !label.isEmpty && label.count <= 10 {
                if lanes.contains(k) {
                    if across.max() == 1 && label.count <= 8 { inlineLabels.append(k) }
                    continue
                }
                let e = spec.edges[k]
                let spacing: CGFloat = label.count <= 5 ? 0.12 : expanded ? 0.14 : 0.21
                let crowded = spec.edges.indices.contains { j in
                    j != k && !lanes.contains(j) && layer[spec.edges[j][0]] == layer[e[0]] &&
                    abs(middle(spec.edges[j]) - middle(e)) < spacing
                }
                if !crowded { inlineLabels.append(k) }
            }
            if !inlineLabels.isEmpty { gap = expanded ? 59 : 52 }
        }
        let widest = across.max() ?? 1
        if longest > 24 { card += longest > 35 && widest >= 3 ? 32 : 16 }
        useList = rows > 7 || widest > 4 || lanes.count > 2 ||
            (widest == 4 && (!lanes.isEmpty || longest > (expanded ? 34 : 22)))
    }

    func frames(width: CGFloat, expanded: Bool) -> [CGRect] {
        let usable = max(1, width - 2 * pad)
        return layer.indices.map { i in
            let pitch = usable / CGFloat(across[i])
            let width = max(1, min(expanded ? 244 : 203, pitch - (snake ? 34 : 14)))
            return CGRect(x: pad + column[i] * usable - width / 2,
                          y: pad + CGFloat(layer[i]) * (card + gap), width: width, height: card)
        }
    }
}

private struct FlowLink {
    var path = Path()
    var start, end, direction: CGPoint
    var outsideX: CGFloat?
    var middle: CGPoint { CGPoint(x: outsideX ?? (start.x + end.x) / 2, y: (start.y + end.y) / 2) }

    init(_ a: CGRect, _ b: CGRect, lane: Int?, caption: Bool, width: CGFloat) {
        if let lane {
            let side: CGFloat = lane == 0 ? 1 : -1
            let inset: CGFloat = caption ? 42 : 7
            let outside = side > 0 ? width - inset : inset
            outsideX = outside
            let down: CGFloat = a.midY < b.midY ? 1 : -1
            start = CGPoint(x: a.midX + side * a.width * 0.27, y: down > 0 ? a.maxY : a.minY)
            end = CGPoint(x: b.midX + side * b.width * 0.27, y: down > 0 ? b.minY : b.maxY)
            direction = CGPoint(x: 0, y: down)
            let top = start.y + 15 * down, bottom = end.y - 15 * down
            let points = [start, CGPoint(x: start.x, y: top), CGPoint(x: outside, y: top),
                          CGPoint(x: outside, y: bottom), CGPoint(x: end.x, y: bottom), end]
            path.move(to: start)
            for j in 1..<(points.count - 1) {
                path.addArc(tangent1End: points[j], tangent2End: points[j + 1], radius: 7)
            }
        } else if a.midY == b.midY {
            let right = a.midX < b.midX
            start = CGPoint(x: right ? a.maxX : a.minX, y: a.midY)
            end = CGPoint(x: right ? b.minX : b.maxX, y: b.midY)
            direction = CGPoint(x: right ? 1 : -1, y: 0)
            path.move(to: start)
        } else {
            start = CGPoint(x: a.midX, y: a.maxY)
            end = CGPoint(x: b.midX, y: b.minY)
            direction = CGPoint(x: 0, y: 1)
            path.move(to: start)
            path.addCurve(to: CGPoint(x: end.x, y: end.y - 7),
                          control1: CGPoint(x: start.x, y: middle.y + 3),
                          control2: CGPoint(x: end.x, y: middle.y - 9))
        }
        path.addLine(to: end)
    }

    func draw(_ context: inout GraphicsContext, color: Color, active: Bool) {
        context.stroke(path, with: .color(color), lineWidth: active ? 2.5 : 1.65)
        let tail = CGPoint(x: end.x - 8 * direction.x, y: end.y - 8 * direction.y)
        var arrow = Path()
        arrow.move(to: end)
        arrow.addLine(to: CGPoint(x: tail.x - 4 * direction.y, y: tail.y + 4 * direction.x))
        arrow.addLine(to: CGPoint(x: tail.x + 4 * direction.y, y: tail.y - 4 * direction.x))
        arrow.closeSubpath()
        context.fill(arrow, with: .color(color))
        context.fill(Path(ellipseIn: CGRect(x: start.x - 3, y: start.y - 3, width: 6, height: 6)), with: .color(color))
    }
}

struct FlowDiagram: View {
    let spec: VisualSpec
    let expanded: Bool
    @State private var selected: Int?
    @State private var hovered: Int?
    private var focus: Int? { hovered ?? selected }

    private func related(_ i: Int) -> Bool {
        guard let focus else { return true }
        return i == focus || spec.edges.contains { $0.contains(i) && $0.contains(focus) }
    }

    private func node(_ i: Int, compact: Bool, height: CGFloat) -> some View {
        let inputs = spec.edges.filter { $0[1] == i }.count
        let outputs = spec.edges.filter { $0[0] == i }.count
        let color: Color = outputs > 1 ? .lilac : outputs == 0 ? .peach : .sea
        let icon = outputs > 1 ? "arrow.triangle.branch" : outputs == 0 ? "flag.fill" :
            inputs == 0 ? "play.fill" : inputs > 1 ? "arrow.triangle.merge" : "arrow.right"
        let active = focus == i
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return Button {
            selected = selected == i ? nil : i
        } label: {
            HStack(spacing: 8) {
                if !compact {
                    Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(color).frame(width: 23, height: 23).background(color.opacity(0.12), in: Circle())
                }
                Text(verbatim: spec.nodes[i]).font(.system(size: expanded ? 14 : 13, weight: .medium))
                    .multilineTextAlignment(.center).foregroundStyle(Color.bright).lineLimit(4).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, compact ? 7 : 12).padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: height).contentShape(shape)
            .background(Color.field, in: shape)
            .background(shape.fill(color.opacity(active ? 0.21 : 0.08)).shadow(color: color.opacity(active ? 0.32 : 0), radius: 9))
            .overlay(shape.fill(color.opacity(active ? 0.17 : 0.05)))
            .overlay(shape.strokeBorder(color.opacity(active ? 1 : 0.42), lineWidth: active ? 1.7 : 1))
        }.buttonStyle(.plain).opacity(related(i) ? 1 : 0.44)
            .onHover { if $0 { hovered = i } else if hovered == i { hovered = nil } }
            .accessibilityLabel(Text(verbatim: spec.nodes[i]))
            .accessibilityValue("\(inputs) giriş, \(outputs) çıkış")
            .accessibilityAddTraits(selected == i ? .isSelected : [])
            .help(spec.nodes[i] + " · \(inputs) giriş, \(outputs) çıkış")
    }

    private func plot(_ map: FlowMap) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let frames = map.frames(width: width, expanded: expanded)
            let links = spec.edges.indices.map { k in
                FlowLink(frames[spec.edges[k][0]], frames[spec.edges[k][1]], lane: map.lanes.firstIndex(of: k),
                         caption: map.inlineLabels.contains(k), width: width)
            }
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    for k in links.indices {
                        let lit = focus.map { spec.edges[k].contains($0) } ?? false
                        let color: Color = map.lanes.contains(k) ? .peach : lit ? .sea : .faint
                        links[k].draw(&context, color: color.opacity(lit ? 1 : focus == nil ? 0.8 : 0.23), active: lit)
                    }
                }.contentShape(Rectangle()).onTapGesture { selected = nil }
                ForEach(map.inlineLabels, id: \.self) { k in
                    let color: Color = map.lanes.contains(k) ? .peach : .lilac
                    let cap: CGFloat = map.lanes.contains(k) ? 74 : spec.edgeLabels[k].count <= 5 ? 48 : 88
                    Text(verbatim: spec.edgeLabels[k]).font(.system(size: expanded ? 12 : 11, weight: .medium))
                        .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Color.ink, in: Capsule()).overlay(Capsule().strokeBorder(color.opacity(0.22)))
                        .frame(maxWidth: cap)
                        .opacity(focus.map { spec.edges[k].contains($0) } == false ? 0.38 : 1)
                        .position(links[k].middle)
                }
                ForEach(spec.nodes.indices, id: \.self) { i in
                    let rect = frames[i]
                    node(i, compact: rect.width < 150, height: rect.height)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }.frame(height: map.height)
    }

    private func connections(_ edges: [Int], includeIsolated: Bool) -> some View {
        let labeled = edges.contains { !spec.edgeLabels[$0].isEmpty }
        return VStack(spacing: 8) {
            ForEach(edges, id: \.self) { k in
                let pair = spec.edges[k]
                HStack(spacing: 8) {
                    node(pair[0], compact: true, height: 40)
                    VStack(spacing: 3) {
                        if !spec.edgeLabels[k].isEmpty {
                            Text(verbatim: spec.edgeLabels[k]).font(.system(size: 11, weight: .medium))
                                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        }
                        Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold))
                    }.foregroundStyle(Color.lilac).frame(width: labeled ? 92 : 24)
                    node(pair[1], compact: true, height: 40)
                }
            }
            if includeIsolated {
                ForEach(spec.nodes.indices, id: \.self) { i in
                    if !spec.edges.contains(where: { $0.contains(i) }) { node(i, compact: true, height: 40) }
                }
            }
        }
    }

    var body: some View {
        let map = FlowMap(spec, expanded: expanded)
        ViewThatFits(in: .horizontal) {
            if !map.useList {
                VStack(spacing: 12) {
                    plot(map)
                    let extra = spec.edgeLabels.indices.filter { !spec.edgeLabels[$0].isEmpty && !map.inlineLabels.contains($0) }
                    if !extra.isEmpty { connections(extra, includeIsolated: false) }
                }.frame(minWidth: 410)
            }
            connections(Array(spec.edges.indices), includeIsolated: true)
        }
    }
}
