import SwiftUI
import AppKit

extension Color {
    init(rgb: UInt32) {self.init(red:Double((rgb>>16)&255)/255,green:Double((rgb>>8)&255)/255,blue:Double(rgb&255)/255)}
    static let ink=Color(rgb:0x0c1017),rail=Color(rgb:0x11161f),field=Color(rgb:0x181f2b)
    static let rule=Color.white.opacity(0.09),faint=Color(rgb:0x9daabd),bright=Color(rgb:0xeff5f8)
    static let surface = Color(rgb:0x161d27), dim = faint, lilac = Color(rgb:0xc3b5ff)
    static let sea=Color(rgb:0x82f0d0),peach=Color(rgb:0xffbc89)
}
extension View {
    func smallTitle()-> some View {self.font(.system(size:10,weight:.bold)).tracking(1.35).foregroundStyle(Color.faint)}
    func surface(_ c: Color, _ r:CGFloat = 10, edge: Color = .clear)->some View {
        self.background(RoundedRectangle(cornerRadius:r,style:.continuous).fill(c))
            .overlay(RoundedRectangle(cornerRadius:r,style:.continuous).strokeBorder(edge,lineWidth:1))
    }
}
struct Action:ButtonStyle {
    var filled=false
    func makeBody(configuration:Configuration)->some View {
        HoverLabel(label:configuration.label,pressed:configuration.isPressed,filled:filled)
    }
    struct HoverLabel:View {
        let label:ButtonStyle.Configuration.Label
        let pressed:Bool, filled:Bool
        @State var hover=false
        func lift(_ b:Bool) {hover=b}
        var body:some View {
            label.contentShape(Rectangle())
                .surface(filled ? Color.sea.opacity(hover ? 1 : 0.92) : Color.white.opacity(hover ? 0.055 : 0),11)
                .opacity(pressed ? 0.7 : 1)
                .onHover(perform:lift)
        }
    }
}


func clip(_ text:String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text,forType:.string)
}
