import SwiftUI

struct AtlasTarget:View {
    let entry:AtlasTrail.Entry
    let tint:Color
    var body:some View {
        VStack(alignment:.leading,spacing:3) {
            HStack(spacing:6) {
                Image(systemName:entry.icon).font(.system(size:11.5)).foregroundStyle(tint)
                Text(verbatim:entry.target).font(.system(size:12,weight:.medium,design:.monospaced))
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(Color.bright)
                if entry.count>1 {
                    Text("×\(entry.count)").foregroundStyle(tint).font(.caption.monospacedDigit()).fixedSize()
                }
            }
            Text(verbatim:entry.location).font(.system(size:11.5)).foregroundStyle(Color.faint)
                .lineLimit(1).truncationMode(.middle)
        }.frame(maxWidth:.infinity,alignment:.leading).multilineTextAlignment(.leading)
            .help(entry.target+" · "+entry.location)
    }
}

private struct AtlasPager:View {
    @Binding var page:Int
    let pages:Int
    private func step(_ delta:Int)->some View {
        Button {page=min(page,pages-1)+delta} label:{
            Image(systemName:delta>0 ? "chevron.right":"chevron.left")
                .font(.system(size:10,weight:.semibold)).frame(width:24,height:23)
        }.buttonStyle(Action()).disabled(delta>0 ? page>=pages-1:page==0)
            .accessibilityLabel(delta>0 ? "Sonraki sayfa":"Önceki sayfa")
    }
    var body:some View {
        if pages>1 {
            HStack(spacing:1) {
                step(-1)
                Text("\(min(page+1,pages))/\(pages)").font(.system(size:11)).monospacedDigit()
                step(1)
            }.fixedSize().foregroundStyle(Color.faint)
        }
    }
}

struct AtlasHistory:View {
    let trail:AtlasTrail
    let tint:Color
    @State private var page=0
    var body:some View {
        let pages=(trail.entries.count+3)/4
        if pages>0 {
            VStack(alignment:.leading,spacing:5) {
                HStack {
                    Label(trail.limited ? "Son işlemler · Kısmi geçmiş":"Son işlemler",systemImage:"clock")
                        .foregroundStyle(Color.faint).font(.caption)
                    Spacer()
                    AtlasPager(page:$page,pages:pages)
                }
                ForEach(trail.entries.dropFirst(min(page,pages-1)*4).prefix(4)) {e in
                    HStack(spacing:12) {
                        AtlasTarget(entry:e,tint:tint)
                        Text(e.verb).font(.caption).fixedSize().foregroundStyle(e.status=="error" ? Color.peach:e.status=="running" ? tint:.faint)
                    }.padding(.vertical,5)
                }
            }.textSelection(.enabled)
        }
    }
}

private struct AtlasFolderTile:View {
    let folder:String
    let map:AtlasOverview
    let select:()->Void
    private var current:AtlasOverview.Visit? {map.focused[folder]}
    private var writing:Bool {
        guard let write=map.write,write.live else {return false}
        return AtlasInventory.parent(write.path)==folder
    }
    private var tint:Color {writing ? .peach:current?.specialist?.color ?? .lilac}
    // A large folder uses aggregated blocks. Never render one SwiftUI
    // subview per file for a large repository.
    private struct Mark {
        var read=false,edited=false,active=false
    }
    private func marks(_ paths:[String])->[Mark] {
        var marks=Array(repeating:Mark(),count:min(12,paths.count))
        for (index,path) in paths.enumerated() {
            let k=index*marks.count/paths.count
            if map.changed.contains(path) {marks[k].edited=true}
            if map.read.contains(path) {marks[k].read=true}
            if current?.entry.name=="read_file" && current?.entry.path==path || map.edits[path]?.live==true {
                marks[k].active=true
            }
        }
        return marks
    }
    var body:some View {
        let paths=map.files[folder] ?? []
        let live=current != nil || writing
        let label=folder=="." ? "Proje kökü":folder
        let read=paths.filter{map.read.contains($0)}.count
        let info="\(label) · \(paths.count) dosya · \(read) okundu" + (writing ? " · Ana ajan":current.map{" · "+$0.label} ?? "")
        return Button(action:select) {
            VStack(alignment:.leading,spacing:10) {
                HStack(spacing:6) {
                    Image(systemName:"folder").foregroundStyle(live ? tint:Color.faint)
                    Text(verbatim:label).font(.system(size:12,weight:.medium)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength:0)
                    if live {Circle().fill(tint).frame(width:6,height:6)}
                    else {Text("\(paths.count)").monospacedDigit().font(.caption).foregroundStyle(Color.faint)}
                }
                HStack(spacing:5) {
                    if paths.isEmpty {
                        Text("Dosya kaydı yok").font(.caption).foregroundStyle(Color.faint)
                    }
                    ForEach(Array(marks(paths).enumerated()),id:\.offset) {_,mark in
                        let color:Color=mark.active ? tint:mark.edited ? .peach:mark.read ? .sea.opacity(0.7):.faint.opacity(0.33)
                        RoundedRectangle(cornerRadius:3).fill(color).frame(maxWidth:12).frame(height:13)
                            .overlay {if mark.active {RoundedRectangle(cornerRadius:4).stroke(tint,lineWidth:1).padding(-2)}}
                    }
                }.frame(height:15)
            }.padding(.horizontal,11).padding(.vertical,10)
                .surface(live ? tint.opacity(0.055):Color.ink.opacity(0.49),10,edge:live ? tint.opacity(0.46):.rule)
        }.buttonStyle(Action()).help(info).accessibilityLabel(info).accessibilityHint("Klasördeki dosyaları göster")
    }
}

private struct AtlasFolderView:View {
    let folder:String
    let map:AtlasOverview
    let back:()->Void
    @State private var page=0
    private func file(_ path:String)->some View {
        let edit=map.edits[path],visit=map.visits[path]
        let color:Color=edit != nil ? .peach:visit?.specialist?.color ?? .faint
        let verb=edit?.label ?? visit?.entry.verb ?? (map.read.contains(path) ? "Okundu":"Kayıt yok")
        let line=visit?.entry.line.map{" · \($0). satır"} ?? ""
        let count=visit?.entry.count ?? 0
        return HStack(spacing:8) {
            Image(systemName:edit==nil ? "doc.text":"pencil.line").foregroundStyle(color)
            Text(verbatim:(path as NSString).lastPathComponent)
                .font(.system(size:12,design:.monospaced)).lineLimit(1).truncationMode(.middle)
            if count>1 {Text("×\(count)").monospacedDigit().foregroundStyle(Color.faint)}
            if edit==nil && !line.isEmpty {Text(verbatim:line).foregroundStyle(Color.faint).lineLimit(1)}
            Spacer(minLength:2)
            if visit != nil || edit != nil {
                Text(verbatim:edit==nil ? visit?.label ?? "":"Ana ajan").foregroundStyle(color).lineLimit(1)
            }
            Text(verb).foregroundStyle(visit?.entry.status=="error" ? Color.peach:Color.faint).fixedSize()
        }.font(.caption).frame(height:29).help(path+line)
    }
    var body:some View {
        let paths=map.orderedPaths(folder)
        let pages=max(1,(paths.count+4)/5)
        VStack(alignment:.leading,spacing:5) {
            HStack(spacing:8) {
                Button(action:back){Label("Geri",systemImage:"arrow.left").foregroundStyle(Color.lilac).padding(5)}
                    .buttonStyle(Action()).fixedSize()
                Text(verbatim:AtlasInventory.display(folder)).lineLimit(1).truncationMode(.middle)
                    .fontWeight(.medium).help(folder)
                Spacer(minLength:2)
                Text("\(paths.count) dosya").font(.caption).foregroundStyle(Color.faint)
                AtlasPager(page:$page,pages:pages)
            }
            VStack(alignment:.leading,spacing:2) {
                if let v=map.actions[folder] {
                    HStack {
                        AtlasTarget(entry:v.entry,tint:v.specialist?.color ?? .lilac)
                        Text(v.label+" · "+v.entry.verb).font(.caption).foregroundStyle(Color.faint)
                    }.padding(.vertical,5)
                    if !paths.isEmpty {Divider()}
                }
                ForEach(paths.dropFirst(min(page,pages-1)*5).prefix(5),id:\.self) {path in file(path)}
                if paths.isEmpty && map.actions[folder]==nil {
                    Text("Bu klasörde görüntülenebilir dosya kaydı yok.").foregroundStyle(Color.faint)
                }
            }.padding(.horizontal,12).padding(.vertical,6).surface(.ink.opacity(0.47),10,edge:.rule)
        }
    }
}

private struct AtlasWriteRow:View {
    let change:AtlasWrite
    let count:Int
    var body:some View {
        HStack(spacing:10) {
            Image(systemName:change.create ? "doc.badge.plus":"pencil.line").foregroundStyle(Color.peach)
                .frame(width:32,height:32).surface(.peach.opacity(0.1),9)
            Text("Ana ajan").fontWeight(.semibold).fixedSize()
            VStack(alignment:.leading,spacing:3) {
                Text(verbatim:(change.path as NSString).lastPathComponent).font(.system(size:12,design:.monospaced))
                Text(verbatim:AtlasInventory.display(AtlasInventory.parent(change.path))).font(.caption).foregroundStyle(Color.faint)
            }.lineLimit(1).truncationMode(.middle).help(change.path)
            Spacer(minLength:3)
            if count>1 {Text("\(count) dosya").font(.caption).foregroundStyle(Color.faint)}
            Text(change.label).font(.system(size:11.5,weight:.medium)).foregroundStyle(change.changed ? Color.sea:.peach)
        }.padding(10).surface(.ink.opacity(0.48),10,edge:.peach.opacity(0.42))
    }
}

struct AtlasBoard:View,Equatable {
    let helpers:[Activity]
    let writes:[AtlasWrite]
    let finished:Bool
    @State private var expanded:Bool?
    @State private var folder:String?
    @State private var page=0
    @State private var filtering=false
    @State private var query=""
    // Avoid rebuilding a large board for every streamed answer token.
    static func ==(lhs:Self,rhs:Self)->Bool {
        lhs.finished==rhs.finished && lhs.writes==rhs.writes && lhs.helpers.count==rhs.helpers.count &&
        zip(lhs.helpers,rhs.helpers).allSatisfy{a,b in
            a.id==b.id && a.status==b.status && a.trail?.entries==b.trail?.entries &&
            a.trail?.readPaths==b.trail?.readPaths && (a.inventory==nil)==(b.inventory==nil)
        }
    }
    private func tiles(_ map:AtlasOverview)->some View {
        let choices=query.isEmpty ? map.folders:map.folders.filter{AtlasInventory.display($0).localizedStandardContains(query)}
        let pages=max(1,(choices.count+5)/6)
        let displayed=choices.dropFirst(min(page,pages-1)*6).prefix(6)
        return VStack(alignment:.leading,spacing:9) {
            if filtering {
                HStack {
                    Image(systemName:"magnifyingglass")
                    TextField("Klasör ara",text:$query).textFieldStyle(.plain)
                        .onChange(of:query){_,_ in page=0}
                    Button {query="";filtering=false} label:{Image(systemName:"xmark.circle")}.buttonStyle(.plain)
                        .accessibilityLabel("Klasör aramasını kapat")
                }.padding(8).surface(.field,8,edge:.rule)
            }
            if choices.isEmpty {Text("Eşleşen klasör yok.").foregroundStyle(Color.faint)}
            LazyVGrid(columns:[GridItem(.adaptive(minimum:185,maximum:390),spacing:8)],spacing:8) {
                ForEach(displayed,id:\.self) {name in
                    AtlasFolderTile(folder:name,map:map) {folder=name;expanded=true}
                }
            }
            HStack(spacing:6) {
                Label("\(map.read.count) dosya okundu",systemImage:"doc.text")
                if map.searches>0 {Text("·  \(map.searches) arama")}
                if !map.changed.isEmpty {Text("·  \(map.changed.count) değişiklik").foregroundStyle(Color.peach)}
                Spacer(minLength:0)
                AtlasPager(page:$page,pages:pages)
            }.font(.caption).foregroundStyle(Color.faint).monospacedDigit()
        }
    }
    var body:some View {
        let map=AtlasOverview(helpers:helpers,writes:writes)
        let open=expanded ?? !finished
        if let change=map.write {AtlasWriteRow(change:change,count:map.changed.count)}
        if !map.folders.isEmpty {
            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:5) {
                    Button {expanded = !open} label:{
                        HStack(spacing:7) {
                            Image(systemName:"map").foregroundStyle(Color.lilac)
                            Text("Canlı Atlas").fontWeight(.semibold).fixedSize()
                            Image(systemName:open ? "chevron.up":"chevron.down").font(.system(size:9)).foregroundStyle(Color.faint)
                            Spacer(minLength:0)
                            if let name=map.project {
                                Text(verbatim:name).lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(Color.faint)
                            }
                            Text(map.project==nil ? "İşlem hedefleri":open ? "·  \(map.count) dosya":"·  \(map.read.count)/\(map.count) okundu")
                                .font(.caption).foregroundStyle(Color.faint).fixedSize()
                            if map.limited {Text("Kısmi").foregroundStyle(Color.peach).font(.caption)}
                        }.frame(minHeight:23).contentShape(Rectangle())
                    }.buttonStyle(Action())
                        .help("Yerel dosya adları. Yeşil bloklar başarılı okumaları, turuncu bloklar değişiklikleri, çerçeve son işlemi gösterir. Büyük klasörlerde bir blok birden çok dosyayı temsil eder.")
                    if open && folder==nil && map.folders.count>6 {
                        Button {filtering.toggle();query="";page=0;expanded=true} label:{
                            Image(systemName:"magnifyingglass").frame(width:24,height:23)
                        }.buttonStyle(Action()).help("Klasör ara")
                    }
                }
                if open {
                    if let folder {
                        AtlasFolderView(folder:folder,map:map){self.folder=nil}.id(folder)
                    } else {tiles(map)}
                }
            }.padding(.top,4)
        }
    }
}
