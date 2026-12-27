import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ImageIO

struct AttachmentButton:View {
    @EnvironmentObject private var s:Studio
    private func choose() {
        guard s.canAttachImages else {return}
        let picker=NSOpenPanel()
        picker.title="Mesaja görsel ekle"
        picker.prompt="Ekle"
        picker.message="En fazla \(ChatImage.maxCount) görsel. Seçtiğin görseller yalnızca bu istekle modele gönderilir."
        picker.allowedContentTypes=[.png,.jpeg,.heic,.heif,.webP,.tiff]
        picker.canChooseDirectories=false
        picker.allowsMultipleSelection=true
        picker.resolvesAliases=false
        let conversation=s.thread.id
        if picker.runModal() == .OK, s.thread.id==conversation, s.canAttachImages {
            s.addImageFiles(picker.urls)
        }
    }
    var body:some View {
        if s.imageEnabled {
            Button(action:choose) {
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:6) {
                        Image(systemName:"photo.badge.plus").font(.system(size:14,weight:.medium))
                        Text("Görsel ekle")
                    }.padding(.horizontal,9).fixedSize()
                    Image(systemName:"photo.badge.plus").font(.system(size:15,weight:.medium)).frame(width:30)
                }.frame(height:28)
                    .foregroundStyle(s.canAttachImages ? Color.sea:Color.faint)
                    .surface(.sea.opacity(0.065),8,edge:.sea.opacity(0.14))
            }.buttonStyle(Action()).keyboardShortcut("i",modifiers:[.command,.shift])
                .disabled(!s.canAttachImages)
                .accessibilityLabel("Görsel ekle")
                .help(s.draftImages.count>=ChatImage.maxCount
                      ? "Bir mesaja en fazla \(ChatImage.maxCount) görsel ekleyebilirsin."
                      : "Görsel ekle  ⇧⌘I  ·  Mesaja bir görsel yapıştırabilir veya dosya bırakabilirsin.")
        }
    }
}

private struct ImagePreview:View {
    let image:ChatImage
    let number:Int
    @Binding var open:Bool
    var body:some View {
        VStack(spacing:12) {
            HStack(spacing:10) {
                Label("Görsel \(number)",systemImage:"photo").font(.headline)
                Text(verbatim:"\(image.width) × \(image.height) px")
                    .font(.caption).foregroundStyle(Color.faint)
                Spacer()
                Button {open=false} label:{
                    Image(systemName:"xmark").frame(width:26,height:26)
                }.buttonStyle(Action()).accessibilityLabel("Kapat").keyboardShortcut(.cancelAction)
            }
            if let source=NSImage(data:image.data) {
                Image(nsImage:source).resizable().scaledToFit()
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(Color.ink).clipShape(RoundedRectangle(cornerRadius:10))
                    .accessibilityLabel("Mesaj eki \(number)")
            }
        }.padding(14).frame(width:540,height:400)
            .background(Color.rail).foregroundStyle(Color.bright)
    }
}

private struct AttachmentTile:View {
    let image:ChatImage
    let number:Int
    var remove:(()->Void)?
    @State private var open=false
    @State private var thumbnail:NSImage?

    private var size:CGFloat {remove == nil ? 76:54}
    var body:some View {
        Button {open=true} label:{
            ZStack {
                if let thumbnail {
                    Image(nsImage:thumbnail).resizable().scaledToFit()
                } else {
                    Image(systemName:"photo").foregroundStyle(Color.faint)
                }
            }.frame(width:size,height:size)
                .background(Color.ink).clipShape(RoundedRectangle(cornerRadius:10))
                .overlay {RoundedRectangle(cornerRadius:10).strokeBorder(Color.rule)}
        }.buttonStyle(.plain)
            .accessibilityLabel("Görsel \(number) · Büyüt")
            .help("Görseli büyüt · \(image.width) × \(image.height) px")
            .popover(isPresented:$open){ImagePreview(image:image,number:number,open:$open)}
            .overlay(alignment:.topTrailing) {
                if let remove {
                    Button(action:remove) {
                        Image(systemName:"xmark").font(.system(size:9,weight:.bold))
                            .foregroundStyle(Color.bright).frame(width:19,height:19)
                            .background(Color.rail,in:Circle()).overlay {Circle().strokeBorder(Color.rule)}
                    }.buttonStyle(.plain).offset(x:5,y:-4).help("Görseli kaldır")
                        .accessibilityLabel("Görsel \(number) ekini kaldır")
                }
            }
            .task(id:image.id) {
                // Decode only a small thumbnail while the composer or chat is visible.
                let options=[kCGImageSourceCreateThumbnailFromImageAlways:true,
                             kCGImageSourceThumbnailMaxPixelSize:160] as CFDictionary
                if let source=CGImageSourceCreateWithData(image.data as CFData,nil),
                   let cg=CGImageSourceCreateThumbnailAtIndex(source,0,options) {
                    thumbnail=NSImage(cgImage:cg,size:.zero)
                }
            }
    }
}

struct AttachmentStrip:View {
    @EnvironmentObject private var s:Studio
    var body:some View {
        if !s.draftImages.isEmpty {
            HStack(spacing:13) {
                ForEach(Array(s.draftImages.enumerated()),id:\.element.id){ index,image in
                    AttachmentTile(image:image,number:index+1,remove:{s.removeImage(image.id)})
                        .disabled(s.active)
                }
                VStack(alignment:.leading,spacing:4) {
                    Text("\(s.draftImages.count) / \(ChatImage.maxCount) görsel")
                        .font(.system(size:12,weight:.semibold)).foregroundStyle(Color.sea)
                    Text("Yalnızca bu istekle modele gider. Arşive kaydedilmez.")
                        .font(.system(size:11)).foregroundStyle(Color.faint)
                        .fixedSize(horizontal:false,vertical:true)
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.padding(.horizontal,6).padding(.top,4)
        }
    }
}

struct SentAttachments:View {
    let images:[ChatImage]
    let count:Int
    var body:some View {
        if images.isEmpty {
            Label("\(count) görsel · Kopyası saklanmadı",systemImage:"photo")
                .font(.system(size:12,weight:.medium)).foregroundStyle(Color.faint)
                .padding(.horizontal,10).padding(.vertical,6).surface(.white.opacity(0.04),9)
                .help("Bu mesajı yeniden göndermek istersen görselleri tekrar ekle.")
        } else {
            HStack(spacing:8) {
                ForEach(Array(images.enumerated()),id:\.element.id){ index,image in
                    AttachmentTile(image:image,number:index+1)
                }
            }
        }
    }
}

struct AttachmentInput:ViewModifier {
    @EnvironmentObject private var s:Studio
    let focused:Bool
    @State private var targeted=false
    func body(content:Content)->some View {
        content.background {
            if focused && s.imageEnabled {ImagePasteTarget(studio:s).allowsHitTesting(false)}
        }
        .dropDestination(for:URL.self) { urls,_ in
            guard s.imageEnabled,!urls.isEmpty,urls.allSatisfy(\.isFileURL) else {return false}
            s.addImageFiles(urls)
            return true
        } isTargeted:{targeted=$0}
        .overlay {
            if targeted && s.canAttachImages {
                RoundedRectangle(cornerRadius:20).fill(Color.rail.opacity(0.96))
                    .overlay {RoundedRectangle(cornerRadius:20).strokeBorder(Color.sea,style:StrokeStyle(lineWidth:1.5,dash:[6,5]))}
                    .overlay {
                        Label("Görseli buraya bırak",systemImage:"photo.badge.plus")
                            .font(.system(size:14,weight:.semibold)).foregroundStyle(Color.sea)
                    }.allowsHitTesting(false)
            }
        }
    }
}

// The native field editor normally handles ⌘V before SwiftUI's paste command.
// Scope interception to that editor, in this app, while this composer has focus.
private struct ImagePasteTarget:NSViewRepresentable {
    let studio:Studio
    func makeNSView(context:Context)->NSView {
        let view=NSView()
        context.coordinator.monitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak studio,weak view] event in
            guard let studio,studio.imageEnabled,let view,let window=view.window,
                  window.isKeyWindow,event.window===window,
                  let editor=window.firstResponder as? NSTextView,
                  editor.convert(editor.visibleRect,to:nil).intersects(view.convert(view.bounds,to:nil)),
                  event.modifierFlags.intersection([.command,.shift,.control,.option]) == .command,
                  event.charactersIgnoringModifiers?.lowercased()=="v" else {return event}
            let board=NSPasteboard.general
            // Leave ordinary text and rich text entirely to the native editor.
            guard board.availableType(from:[.string,.rtf]) == nil else {return event}
            if let files=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],
               !files.isEmpty {
                guard files.allSatisfy({UTType(filenameExtension:$0.pathExtension)?.conforms(to:.image)==true}) else {return event}
                studio.addImageFiles(files)
                return nil
            }
            let types:[UTType]=[.png,.jpeg,.heic,.heif,.webP,.tiff]
            if let type=board.availableType(from:types.map{NSPasteboard.PasteboardType($0.identifier)}),
               let data=board.data(forType:type) {
                studio.addImageData(data)
                return nil
            }
            return event
        }
        return view
    }
    func sizeThatFits(_ proposal:ProposedViewSize,nsView:NSView,context:Context)->CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
    func updateNSView(_ view:NSView,context:Context) {}
    final class Coordinator {var monitor:Any?}
    func makeCoordinator()->Coordinator {Coordinator()}
    static func dismantleNSView(_ view:NSView,coordinator:Coordinator) {
        if let monitor=coordinator.monitor {NSEvent.removeMonitor(monitor)}
        coordinator.monitor=nil
    }
}
