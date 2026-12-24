import SwiftUI

struct IconButton:View {
    let icon:String
    let label:String
    var tint=Color.white.opacity(0.75)
    var size:CGFloat=14
    var background=false
    let run:()->Void
    @State private var hot=false
    var body:some View {
        Button(action:run) {
            Image(systemName:icon).font(.system(size:size,weight:.medium)).foregroundStyle(hot ? .white : tint)
                .frame(width:28,height:28)
                .background(Color.white.opacity(hot ? 0.16 : (background ? 0.08 : 0.001)),in:Circle())
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label).onHover {hot=$0}
    }
}
