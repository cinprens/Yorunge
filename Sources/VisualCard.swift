import SwiftUI
import AppKit
import UniformTypeIdentifiers

private struct VisualGrid:View {
    let rows:[[String]]
    let exporting:Bool

    private func grid(_ compact:Bool)->some View {
        VStack(alignment:.leading,spacing:0) {
            ForEach(rows.indices,id:\.self) { i in
                HStack(alignment:.top,spacing:0) {
                    ForEach(rows[i].indices,id:\.self) { j in
                        Text(verbatim:rows[i][j]).fixedSize(horizontal:false,vertical:true)
                            .font(.system(size:compact ? 12:13,weight:i==0 ? .semibold:.regular))
                            .monospacedDigit().foregroundStyle(i==0 ? Color.sea:Color.bright)
                            .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                            .padding(.horizontal,10).padding(.vertical,9)
                    }
                }.background(i==0 ? Color.sea.opacity(0.07) : (i%2==0 ? .white.opacity(0.02):.clear))
                if i<rows.count-1 {Rectangle().fill(Color.rule).frame(height:1)}
            }
        }.surface(.ink.opacity(0.32),10,edge:.rule)
    }
    var body:some View {
        if !exporting && (rows.first?.count ?? 0)>4 {
            ScrollView(.horizontal) {grid(false).frame(minWidth:CGFloat(rows[0].count)*136)}
        } else {grid(exporting)}
    }
}

private struct VisualTimeline:View {
    let events:[VisualEvent]
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            ForEach(events.indices,id:\.self) {i in
                let event=events[i]
                let color:[Color]=[.sea,.lilac,.peach]
                HStack(alignment:.top,spacing:13) {
                    Text(verbatim:event.date).font(.system(size:12.5,weight:.medium)).foregroundStyle(Color.faint)
                        .frame(width:95,alignment:.trailing).fixedSize(horizontal:false,vertical:true)
                    Circle().fill(color[i%3]).frame(width:9,height:9).padding(.top,4)
                        .background(Circle().fill(color[i%3].opacity(0.12)).frame(width:19,height:19).offset(y:2))
                    VStack(alignment:.leading,spacing:5) {
                        Text(verbatim:event.label).font(.system(size:14,weight:.semibold))
                        if let info=event.detail,!info.isEmpty {
                            Text(verbatim:info).font(.system(size:13)).foregroundStyle(Color.faint).lineSpacing(2)
                        }
                    }.fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:0)
                }.padding(.bottom,i==events.count-1 ? 0:21)
                    .background(alignment:.topLeading) {
                        if i < events.count-1 {
                            Rectangle().fill(Color.rule).frame(width:1).padding(.top,19).offset(x:112)
                        }
                    }
            }
        }.padding(.vertical,6)
    }
}

struct VisualContent:View {
    let spec:VisualSpec
    let kind:VisualKind
    var expanded=false
    var exporting=false
    @ViewBuilder var body:some View {
        switch kind {
        case .flow: FlowDiagram(spec:spec,expanded:expanded)
        case .timeline: VisualTimeline(events:spec.events)
        case .table: VisualGrid(rows:spec.dataRows,exporting:exporting)
        case .line,.bar,.donut: PlotDiagram(spec:spec,kind:kind,expanded:expanded)
        }
    }
}

@MainActor enum VisualExport {
    static func png(_ spec:VisualSpec, kind:VisualKind) -> Data? {
        let page=VStack(alignment:.leading,spacing:22) {
            Text(verbatim:spec.title).font(.system(size:23,weight:.semibold,design:.rounded))
            VisualContent(spec:spec,kind:kind,expanded:true,exporting:true)
        }.padding(32).frame(width:920,alignment:.leading)
            .foregroundStyle(Color.bright).background(Color.ink).environment(\.colorScheme,.dark)
        let renderer=ImageRenderer(content:page)
        renderer.scale=2
        guard let image=renderer.cgImage else {return nil}
        return NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])
    }
}

struct VisualCard:View {
    let spec:VisualSpec
    var expanded=false
    var initial:VisualKind?=nil
    @State private var choice:VisualKind?
    @State private var showLarge=false
    @State private var copied=false
    @State private var error=false
    private var types:[VisualKind] {
        if !spec.series.isEmpty {
            var options:[VisualKind]=[.bar]
            if spec.labels.count>1 {options.append(.line)}
            if spec.canDonut {options.append(.donut)}
            return options+[.table]
        }
        return spec.kind == .table ? [.table]:[spec.kind,.table]
    }
    private var kind:VisualKind {
        if let value=choice ?? initial, types.contains(value) {return value}
        return spec.kind
    }
    private func export(copy:Bool) {
        guard let data=VisualExport.png(spec,kind:kind) else {error=true;return}
        if copy {
            NSPasteboard.general.clearContents()
            copied=NSPasteboard.general.setData(data,forType:.png)
            error = !copied
        } else {
            let panel=NSSavePanel()
            panel.allowedContentTypes=[.png]
            panel.nameFieldStringValue="Yorunge-"+kind.rawValue+".png"
            guard panel.runModal() == .OK, let url=panel.url else {return}
            do {try data.write(to:url,options:.atomic)} catch {self.error=true}
        }
    }
    private var actions:some View {
        HStack(spacing:5) {
            HStack(spacing:2) {
                ForEach(types,id:\.self){option in
                    let active=option==kind
                    let label=option == .table && spec.kind != .table ? "Veri":option.title
                    Button {choice=option} label:{
                        HStack(spacing:5) {
                            Image(systemName:option.icon).font(.system(size:12,weight:.medium))
                            if active || expanded || types.count<=2 {
                                Text(label).font(.system(size:12,weight:.medium)).fixedSize()
                            }
                        }.frame(minWidth:16).padding(.horizontal,9).frame(height:29)
                            .foregroundStyle(active ? Color.sea:Color.faint).surface(active ? .sea.opacity(0.1):.clear,8)
                    }.buttonStyle(Action()).help(label).accessibilityLabel(label)
                        .accessibilityAddTraits(active ? .isSelected:[])
                }
            }.padding(3).surface(.ink.opacity(0.62),11,edge:.rule)
            Spacer(minLength:1)
            if copied {Image(systemName:"checkmark").foregroundStyle(Color.sea)}
            Menu {
                Button("Görseli kopyala"){export(copy:true)}
                Button("Veriyi kopyala"){clip(spec.tableText);copied=true}
                Divider()
                Button("PNG olarak kaydet…"){export(copy:false)}
            } label:{
                Image(systemName:"square.and.arrow.up").font(.system(size:15)).frame(width:30,height:28)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Kopyala veya PNG olarak kaydet")
                .accessibilityLabel("Görseli dışa aktar")
            if !expanded {
                Button {showLarge=true} label:{
                    Image(systemName:"arrow.up.left.and.arrow.down.right").font(.system(size:14)).frame(width:30,height:30)
                }.buttonStyle(Action()).help("Büyüt").accessibilityLabel("Görseli büyüt")
            }
        }.foregroundStyle(Color.faint).textSelection(.disabled)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text(verbatim:spec.title).font(.system(size:expanded ? 21:17,weight:.semibold,design:.rounded))
                .fixedSize(horizontal:false,vertical:true).foregroundStyle(Color.bright)
            VisualContent(spec:spec,kind:kind,expanded:expanded).id(kind)
            Rectangle().fill(Color.rule).frame(height:1)
            actions.padding(.top,-4)
        }.lineSpacing(0).textSelection(.disabled).padding(expanded ? 21:17)
            .frame(maxWidth:.infinity,alignment:.leading).surface(.surface,16,edge:.rule)
            .sheet(isPresented:$showLarge){VisualInspector(spec:spec,initial:kind)}
            .task(id:copied) {
                guard copied else {return}
                do {try await Task.sleep(for:.seconds(1.6));copied=false} catch {}
            }
            .alert("Görsel dışa aktarılamadı.",isPresented:$error){Button("Tamam",role:.cancel){}}
    }
}

private struct VisualInspector:View {
    let spec:VisualSpec
    let initial:VisualKind
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(spacing:0) {
            HStack {
                Label("Görseli incele",systemImage:"viewfinder").font(.system(size:15,weight:.medium))
                Spacer()
                Button {dismiss()} label:{Image(systemName:"xmark").frame(width:30,height:30)}
                    .buttonStyle(Action()).keyboardShortcut(.cancelAction).accessibilityLabel("Kapat")
            }.padding(.horizontal,22).frame(height:54)
            ScrollView {
                VisualCard(spec:spec,expanded:true,initial:initial).padding(.horizontal,20).padding(.bottom,20)
            }
        }.frame(width:840,height:588).background(Color.ink).foregroundStyle(Color.bright).preferredColorScheme(.dark)
    }
}

struct TablePreview:View {
    let spec:VisualSpec
    @State private var show=false
    var body:some View {
        Button {show=true} label:{
            Label("Grafiğe çevir",systemImage:"chart.bar.fill").font(.system(size:12,weight:.medium))
                .foregroundStyle(Color.sea).padding(.horizontal,10).frame(height:29).surface(.sea.opacity(0.09),8)
        }.buttonStyle(Action()).textSelection(.disabled).help("Bu Mac’te çiz. Modele yeni istek gönderilmez.")
            .sheet(isPresented:$show){VisualInspector(spec:spec,initial:.bar)}
    }
}
