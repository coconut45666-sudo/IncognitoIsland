import SwiftUI

struct IslandView:View {
    @ObservedObject var model:IslandModel
    @ObservedObject var access:AccessSession
    var snapshot=false
    var boardPreview:CGImage?
    @FocusState private var focusSearch:Bool
    @State private var hoveredFilter:ContentKind?
    private let accent = Color.sky
    var body:some View {
        ZStack {
            NotchShape().fill(.black)
            if access.phase != .closed {
                VStack(spacing:0) {
                    header
                    if access.unlocked {
                        library
                    } else {
                        lock
                    }
                }.padding(.horizontal,26).padding(.bottom,access.unlocked ? 0 : 18)
            }
        }
        .clipShape(NotchShape())
        .environment(\.locale, model.language.locale)
        .preferredColorScheme(.dark).environment(\.colorScheme,.dark)
        .onChange(of:model.requestFind) {_,_ in if access.permitsAction {focusSearch=true}}
        .onChange(of:focusSearch) {_,val in model.searchFocused=val}
        .onChange(of:model.searchFocused) {_,val in if !val {focusSearch=false}}
    }

    // In a notched display the two sides of the header are independent.
    // A long localized title can put its count on a second line without
    // extending underneath the camera. The locked body repeats the full name.
    var header: some View {
        GeometryReader { bounds in
            let side = max(0, (bounds.size.width - model.cameraGap) / 2)
            HStack(spacing:0) {
                HStack(spacing:8) {
                    LibraryMark()
                    titleAndCount
                }.frame(width:side, alignment:.leading)
                Spacer(minLength:0)
                headerButtons.frame(width:side, alignment:.trailing)
            }.frame(width:bounds.size.width, height:bounds.size.height)
        }.padding(.horizontal,8).frame(height:model.header)
    }

    private var productName: some View {
        Text(tr(.appName)).font(.system(size:15,weight:.semibold))
            .foregroundStyle(.white).lineLimit(1)
    }

    @ViewBuilder private var titleAndCount: some View {
        if access.unlocked && !model.loading {
            let count = Text(itemCount(model.items.count))
                .font(.system(size:11.5,weight:.medium)).monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.65))
            ViewThatFits(in:.horizontal) {
                HStack(spacing:8) {
                    productName
                    count.padding(.horizontal,7).padding(.vertical,2)
                        .background(.white.opacity(0.105),in:Capsule())
                }.fixedSize()
                HStack(spacing:5) {
                    Text(tr(.appName)).font(.system(size:14,weight:.semibold)).foregroundStyle(.white)
                    Text(itemCount(model.items.count)).font(.system(size:10.5,weight:.medium))
                        .monospacedDigit().foregroundStyle(.white.opacity(0.68))
                        .padding(.horizontal,5).padding(.vertical,2)
                        .background(.white.opacity(0.105),in:Capsule())
                }.fixedSize()
                VStack(alignment:.leading,spacing:1) {
                    productName.minimumScaleFactor(0.82)
                    count.lineLimit(1)
                }
            }
        } else if access.unlocked {
            productName.minimumScaleFactor(0.82)
        } else {
            ViewThatFits(in:.horizontal) {
                productName.fixedSize()
                Color.clear.frame(width:0,height:0)
            }
        }
    }

    private var headerButtons:some View {
        HStack(spacing:8) {
            if access.unlocked {
                HStack(spacing:5) {
                    IconButton(icon:"plus",label:tr(.add),tint:.white,size:15,background:true) {model.event(.pick)}
                    IconButton(icon:access.enabled ? "lock.open.fill" : "touchid",label:access.enabled ? tr(.closeLock) : tr(.enableLock),tint:access.enabled ? .sky : Color.white.opacity(0.78),size:access.enabled ? 13 : 16) {
                        model.event(access.enabled ? .collapse : .changeLock)
                    }
                    IconButton(icon:"globe",label:tr(.language),size:15) {model.event(.languages)}
                    IconButton(icon:"ellipsis.circle",label:tr(.settings),size:16) {model.event(.settings)}
                }.disabled(model.busy || access.evaluating != nil)
            }
            IconButton(icon:"chevron.up",label:tr(.collapse),size:13) {model.event(.collapse)}
        }
    }

    @ViewBuilder private var lock:some View {
        let verifying=access.evaluating != nil
        VStack(spacing:0) {
            Spacer(minLength:0)
            ZStack {
                Circle().fill(RadialGradient(colors:[Color.sky.opacity(0.18),Color.blue.opacity(0)],center:.center,startRadius:0,endRadius:43))
                    .frame(width:88,height:88)
                Image(systemName:"touchid").font(.system(size:45,weight:.light))
                    .foregroundStyle(LinearGradient(colors:[.white,Color(red:0.48,green:0.83,blue:1),Color.sky],startPoint:.topLeading,endPoint:.bottomTrailing))
            }.frame(height:68).accessibilityHidden(true)
            Text(tr(.locked)).font(.system(size:19,weight:.semibold)).foregroundStyle(.white).padding(.top,4)
            Text(access.message ?? tr(.lockedHint))
                .foregroundStyle(access.message == nil ? Color.soft : Color.orange)
                .font(.system(size:12.5)).lineLimit(2).multilineTextAlignment(.center)
                .frame(height:34)
            Button {model.event(.unlock)} label:{
                HStack(spacing:8) {
                    if verifying { ProgressView().controlSize(.small) }
                    Text(verifying ? tr(.verifying) : tr(.unlock))
                }.font(.system(size:13.5,weight:.medium)).foregroundStyle(.white)
                    .padding(.horizontal,21).frame(height:34)
                    .background(Color.blue.gradient,in:Capsule()).contentShape(Capsule())
            }.buttonStyle(.plain).disabled(verifying).padding(.top,9)
            Spacer(minLength:0)
        }.frame(maxWidth:.infinity)
    }

    private var library:some View {
        VStack(spacing:0) {
            VStack(spacing:0) {
                toolbar.padding(.horizontal,13).padding(.vertical,11)
                Rectangle().fill(.white.opacity(0.08)).frame(height:0.7).padding(.horizontal,15)
                browser
            }
            .background(LinearGradient(colors:[Color(white:0.122),Color(white:0.092)],startPoint:.top,endPoint:.bottom))
            .clipShape(RoundedRectangle(cornerRadius:19,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:19,style:.continuous).strokeBorder(.white.opacity(0.095),lineWidth:0.7))
            .overlay {if model.receiving {dropPrompt}}
            footer.frame(height:47)
        }
    }

    private var toolbar:some View {
        HStack(spacing:7) {
            HStack(spacing:1) {
                ForEach(ContentKind.allCases,id:\.self) { type in
                    Button {
                        model.filter=type
                        model.event(.interaction)
                    } label:{
                        Text(type.label).font(.system(size:12.5,weight:model.filter == type ? .semibold : .regular))
                            .foregroundStyle(model.filter == type ? .white : .white.opacity(0.67)).lineLimit(1)
                            .padding(.horizontal,8).frame(height:25)
                            .background {
                                Capsule().fill(Color.white.opacity(model.filter==type ? 0.165 : (hoveredFilter==type ? 0.065 : 0.001)))
                            }.contentShape(Capsule())
                    }.buttonStyle(.plain).onHover {hoveredFilter=$0 ? type:nil}
                }
            }.padding(2.5).background(.black.opacity(0.28),in:Capsule()).fixedSize()
            Spacer(minLength:1)
            HStack(spacing:6) {
                Image(systemName:"magnifyingglass").font(.system(size:12.5,weight:.medium))
                    .foregroundStyle(focusSearch ? Color.sky : Color.soft)
                if snapshot {
                    Text(model.query.isEmpty ? tr(.search) : model.query).foregroundStyle(Color.soft).frame(maxWidth:.infinity,alignment:.leading)
                } else {
                    TextField(tr(.search),text:$model.query).textFieldStyle(.plain)
                        .foregroundStyle(Color.white).focused($focusSearch)
                        .onSubmit {if let first=model.displayed.first {model.select(first.id,modifiers:[]);focusSearch=false}}
                }
                if !model.query.isEmpty {
                    Button {model.query=""} label:{Image(systemName:"xmark.circle.fill").foregroundStyle(Color.soft)}
                        .buttonStyle(.plain).accessibilityLabel(tr(.clearSearch))
                }
            }.font(.system(size:12.5)).padding(.horizontal,10).frame(minWidth:82,idealWidth:145,maxWidth:145).frame(height:29)
                .background(.black.opacity(0.24),in:Capsule())
                .overlay(Capsule().strokeBorder(focusSearch ? accent : Color.white.opacity(0.105),lineWidth:focusSearch ? 1.3 : 0.8))
            HStack(spacing:0) {
                layoutButton(false,"square.grid.2x2.fill",tr(.grid))
                layoutButton(true,"list.bullet",tr(.list))
            }.padding(2).background(.black.opacity(0.25),in:Capsule())
        }
    }
    private func layoutButton(_ list:Bool,_ symbol:String,_ label:String)->some View {
        Button {model.list=list;model.event(.interaction)} label:{
            Image(systemName:symbol).font(.system(size:12.5,weight:.medium))
                .foregroundStyle(model.list == list ? .white : Color.soft)
                .frame(width:30,height:25)
                .background(.white.opacity(model.list == list ? 0.15 : 0.001),in:Capsule())
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }

    private var browser:some View {
        let rows=model.displayed
        return Group {
            if model.loading {
                ProgressView().controlSize(.small)
            } else if rows.isEmpty {
                let empty=model.items.isEmpty
                VStack(spacing:9) {
                    if empty {FolderArt().padding(.bottom,7)}
                    else {Image(systemName:"magnifyingglass").font(.system(size:29)).foregroundStyle(Color.soft).padding(.bottom,3)}
                    Text(empty ? tr(.emptyTitle) : tr(.noMatch))
                        .font(.system(size:16,weight:.medium)).foregroundStyle(.white)
                    Text(empty ? tr(.emptyHint) : tr(.tryName))
                        .font(.system(size:12.5)).foregroundStyle(Color.soft).multilineTextAlignment(.center).padding(.horizontal,14)
                    Button(empty ? tr(.chooseFiles) : tr(.showAll)) {
                        if empty {model.event(.pick)} else {model.query="";model.filter = .all}
                    }.buttonStyle(.plain).foregroundStyle(accent).font(.system(size:13,weight:.medium)).padding(.top,5)
                }
            } else if let boardPreview {
                Image(decorative:boardPreview,scale:2)
                    .resizable().aspectRatio(contentMode:.fit)
            } else {
                FileBoard(model:model).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:rows.isEmpty ? .center : .top)
        .background(Color.black.opacity(0.001))
    }
    private var dropPrompt:some View {
        ZStack {
            RoundedRectangle(cornerRadius:19,style:.continuous)
                .fill(LinearGradient(colors:[Color(red:0.055,green:0.14,blue:0.235),Color(red:0.065,green:0.11,blue:0.19)],startPoint:.top,endPoint:.bottom))
                .overlay(RoundedRectangle(cornerRadius:19,style:.continuous).strokeBorder(accent.opacity(0.85),lineWidth:1.5))
            VStack(spacing:10) {
                Image(systemName:"tray.and.arrow.down.fill").font(.system(size:40,weight:.medium)).foregroundStyle(accent)
                Text(tr(.dropTitle)).font(.system(size:18,weight:.semibold)).foregroundStyle(.white)
                Text(tr(.dropHint)).font(.system(size:13)).foregroundStyle(Color.soft).multilineTextAlignment(.center).padding(.horizontal,16)
            }
        }.allowsHitTesting(false)
    }
    @ViewBuilder private var footer:some View {
        HStack(spacing:7) {
            if model.busy {
                ProgressView().controlSize(.small)
                Text(tr(.working))
            } else if model.departing {
                Label(model.outside ? tr(.release) : tr(.dragOutside),systemImage:"arrow.uturn.backward.circle")
                    .foregroundStyle(Color.sky).fontWeight(.medium)
                Spacer()
                Text(tr(.esc))
            } else if let note=model.notice {
                Image(systemName:model.detail == nil ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(model.detail == nil ? Color.green : .orange)
                Text(note).lineLimit(1)
                Spacer()
                if model.detail != nil {
                    Button(tr(.details)) {model.event(.details)}.buttonStyle(.plain).foregroundStyle(accent)
                }
                IconButton(icon:"xmark",label:tr(.dismiss),size:11){model.event(.clearNotice)}
            } else {
                BoardFooter(selected:model.selected,total:model.displayed.count,secured:access.enabled,language:model.language,event:model.event)
            }
        }
        .font(.system(size:12,weight:.regular)).foregroundStyle(Color.soft).padding(.horizontal,9)
    }
}

struct BoardFooter:View {
    @ObservedObject var selected:SelectionModel
    let total:Int
    let secured:Bool
    let language:AppLanguage
    let event:(IslandEvent)->Void
    // Keep the actions legible even when translations need an extra line.
    private var gestures: some View {
        ViewThatFits(in:.horizontal) {
            HStack(spacing:7) {
                Label(tr(.dropIn),systemImage:"arrow.down.to.line")
                Circle().fill(.white.opacity(0.38)).frame(width:3,height:3)
                Label(tr(.dragOut),systemImage:"arrow.up.to.line")
            }.fixedSize()
            VStack(alignment:.leading,spacing:2) {
                Label(tr(.dropIn),systemImage:"arrow.down.to.line")
                Label(tr(.dragOut),systemImage:"arrow.up.to.line")
            }.font(.system(size:11.5)).fixedSize()
        }
    }
    var body:some View {
        let all=total>0 && selected.ids.count==total
        HStack(spacing:9) {
            // Keep both toggles fixed. A second click on Select All must never
            // land on Restore when the footer switches to its selected state.
            if total>0 || selected.multiple {
                Button {event(.toggleMultiple)} label:{
                    Label(selected.multiple ? tr(.done) : tr(.multi),systemImage:"checklist")
                        .foregroundStyle(selected.multiple ? Color.sky : Color.white.opacity(0.88))
                        .lineLimit(1).minimumScaleFactor(0.86).frame(width:108,height:26)
                        .background(selected.multiple ? Color.sky.opacity(0.15) : .white.opacity(0.105),in:Capsule())
                        .contentShape(Capsule())
                }.buttonStyle(.plain).help(selected.multiple ? tr(.doneHint) : tr(.multiHint))
                Button {event(all ? .clearSelection : .selectAll)} label:{
                    Text(all ? tr(.none) : tr(.selectAll)).fontWeight(.medium).foregroundStyle(Color.sky)
                        .lineLimit(1).minimumScaleFactor(0.88).frame(width:82,height:26)
                        .background(Color.sky.opacity(0.12),in:Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain).disabled(total==0).help(all ? tr(.noneHint) : tr(.allHint))
                Divider().frame(height:14).padding(.horizontal,2)
            }
            if selected.multiple || !selected.ids.isEmpty {
                Text(selectionCount(selected.ids.count, of: total))
                    .font(.system(size:12.5,weight:.medium)).monospacedDigit().foregroundStyle(.white.opacity(0.9)).fixedSize()
                if selected.ids.isEmpty && total>0 {
                    Text(tr(.marquee)).font(.system(size:11.5)).foregroundStyle(Color.soft).lineLimit(2).minimumScaleFactor(0.92)
                }
            } else {
                gestures
            }
            Spacer(minLength:8)
            if !selected.ids.isEmpty {
                Button {event(.restore(selected.ids))} label:{
                    Label(tr(.restore),systemImage:"arrow.uturn.backward").foregroundStyle(.white).fixedSize()
                        .padding(.horizontal,11).frame(height:27).background(Color.blue,in:Capsule())
                }.buttonStyle(.plain)
            } else if !selected.multiple {
                Label(secured ? tr(.lockOnClose) : tr(.noLock),systemImage:secured ? "lock.fill" : "lock.open")
                    .font(.system(size:11.5)).foregroundStyle(Color.soft).padding(.leading,4).fixedSize()
                    .onTapGesture {event(.changeLock)}.help(tr(.lockSettings))
            }
        }.lineLimit(1)
    }
}

struct RestoreBadge:View {
    let count:Int
    let outside:Bool
    var body:some View {
        HStack(spacing:8) {
            Image(systemName:outside ? "arrow.uturn.backward.circle.fill" : "square.stack.3d.up.fill").foregroundStyle(Color.sky)
            Text(outside ? tr(.restoreCount, count) : selectionCount(count))
                .font(.system(size:13,weight:.medium)).foregroundStyle(.white)
        }.padding(.horizontal,14).frame(height:36).background(Color.black.opacity(0.94),in:Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22),lineWidth:0.8)).padding(3)
    }
}
