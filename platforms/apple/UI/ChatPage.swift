import SwiftUI
import AVKit

struct ChatPage:View {
    @Environment(Session.self) var app
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var wallpaper:Image?
    @State private var showDepth=false
    let openMenu:()->Void
    var theme:ChatTheme {app.prefs.theme}
    var body:some View {
        ZStack {
            theme.background(in:scheme).color.ignoresSafeArea()
            if let wallpaper {
                GeometryReader { geo in
                    wallpaper.resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height).clipped().opacity(app.prefs.wallpaperOpacity)
                }.ignoresSafeArea().allowsHitTesting(false)
            }
            VStack(spacing:0) {
                top
                if app.messages.isEmpty && !app.running {
                    Welcome()
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                        .transition(.opacity)
                } else {
                    TranscriptView()
                }
                VStack(spacing:0){
                    if showDepth {
                        DepthPicker()
                            .padding(.horizontal,20).padding(.vertical,16)
                            .chatSurface(theme,radius:22)
                            .padding(.bottom,9)
                    }
                    Composer(showDepth:$showDepth)
                }
                .frame(maxWidth:theme.contentWidth)
                .padding(.horizontal,Platform.desktop ? 24:12)
                .padding(.top,6)
                .padding(.bottom,Platform.desktop ? 23:9)
            }
        }
        .task(id:app.prefs.wallpaper) {
            wallpaper=nil
            if let name=app.prefs.wallpaper,let url=try? Home.asset(name),
               let data=try? Data(contentsOf:url) {wallpaper=Platform.image(data)}
        }
        .onChange(of:app.current.id){_,_ in showDepth=false}
        .foregroundStyle(theme.background(in:scheme).foreground.color)
        .animation(reduceMotion || theme.reduceMotion ? nil:.easeOut(duration:0.18),value:showDepth)
    }
    var top:some View {
        HStack(spacing:7) {
            #if os(iOS)
            IconButton(icon:"sidebar.left",label:"Chats",size:42){openMenu()}.chatSurface(theme,radius:24,interactive:true)
            #endif
            Menu {
                if app.prefs.ordered(.chat).isEmpty {Button(L("Add a model")){app.panel = .services}}
                ForEach(app.prefs.ordered(.chat)) {s in
                    Button{app.chooseModel(s.id)}label:{
                        if app.selected?.id==s.id {Label(s.title,systemImage:"checkmark")}
                        else {Text(s.title)}
                    }
                }
                Divider()
                Button(L("Thinking depth"),systemImage:"slider.horizontal.3"){showDepth.toggle()}
                Button(L("Manage services"),systemImage:"square.stack.3d.up"){app.panel = .services}
            } label: {
                HStack(spacing:6) {
                    Text(app.selected?.title ?? "Vey").lineLimit(1).font(.system(size:Platform.desktop ? 16:17,weight:.semibold))
                    Image(systemName:"chevron.down").font(.system(size:10,weight:.bold)).foregroundStyle(.secondary)
                }.padding(.horizontal,9).frame(height:40)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal:Platform.desktop,vertical:true)
                .accessibilityLabel(Text(L("Select model"))).accessibilityIdentifier("choose-model")
            Spacer(minLength:4)
            if app.current.privateMode {Image(systemName:"eye.slash").foregroundStyle(.secondary).accessibilityLabel(L("Private chat"))}
            HStack(spacing:2){
                if !app.messages.isEmpty || !Platform.desktop {
                    IconButton(icon:"square.and.pencil",label:"New chat",size:Platform.desktop ? 33:40){app.fresh()}.accessibilityIdentifier("new-chat")
                }
                Menu {
                    Button(L("Private chat"),systemImage:"eye.slash"){app.fresh(privateMode:true)}
                    Button(L("Search chats"),systemImage:"magnifyingglass"){app.panel = .library}
                    if !app.messages.isEmpty {
                        Button(L("Export"),systemImage:"square.and.arrow.up"){app.panel = .export}
                        Button(L("Chat instructions"),systemImage:"pencil.and.list.clipboard"){app.panel = .instructions}
                        Button(L("Create checkpoint"),systemImage:"bookmark"){
                            Task {do {try await app.compress()}catch{app.fail(error)}}
                        }.disabled(app.running || app.selected == nil)
                        Button(L("Details"),systemImage:"info.circle"){app.panel = .inspector}
                    }
                    Divider()
                    Button(L("Appearance"),systemImage:"paintbrush"){app.panel = .theme}
                    Button(L("Settings"),systemImage:"gearshape"){app.panel = .settings}
                } label: {
                    Image(systemName:"ellipsis").font(.system(size:17,weight:.semibold)).frame(width:Platform.desktop ? 33:40,height:Platform.desktop ? 33:40)
                        .contentShape(Rectangle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(L("More"))
                    .accessibilityIdentifier("chat-actions")
            }.padding(.horizontal,3).padding(.vertical,1)
                .chatSurface(theme,radius:24)
        }
        .padding(.horizontal,Platform.desktop ? 20:13)
        .padding(.top,Platform.desktop ? 7:6)
        .padding(.bottom,6)
    }
}

struct Welcome:View {
    @Environment(Session.self) var app
    @Environment(\.verticalSizeClass) var vertical
    var body:some View {
        GeometryReader { geo in
            let small=geo.size.height<350
            VStack(spacing:0) {
                Spacer(minLength:0)
                if geo.size.height>142 {
                    Glyph(size:small ? 43 : (Platform.desktop ? 57:59))
                        .padding(.bottom,small ? 11:19)
                }
                if geo.size.height>70 {
                    Text(L(app.current.privateMode ? "Private chat":"What’s on your mind?"))
                        .font(.system(size:small ? 24:(geo.size.width>580 ? 34:28),weight:.semibold,design:.default))
                        .tracking(Language.code=="en" ? -0.7:0.1)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.76)
                        .lineLimit(2)
                        .padding(.horizontal,20)
                }
                if geo.size.height>200 {
                    if app.current.privateMode {
                        Text(L("This chat stays out of history and memory."))
                            .font(.callout).multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.top,10).padding(.horizontal,20)
                    } else if app.selected==nil {
                        Button {app.panel = .services} label:{
                            HStack(spacing:6) {
                                Text(L("Connect a model")).fontWeight(.medium)
                                Image(systemName:"arrow.up.right").font(.caption.weight(.bold))
                            }.padding(.vertical,9).padding(.horizontal,16)
                        }.buttonStyle(.plain).font(.system(size:15)).padding(.top,10)
                            .foregroundStyle(.secondary).accessibilityIdentifier("connect-model")
                    }
                }
                if !small && app.prefs.showSuggestions && !app.current.privateMode {
                    ViewThatFits(in:.horizontal) {
                        HStack(spacing:10){suggestions}.fixedSize()
                        VStack(alignment:.leading,spacing:12){suggestions}.fixedSize()
                    }.padding(.top,app.selected==nil ? 16:27)
                }
                Spacer(minLength:0)
                if !small {Color.clear.frame(height:min(42,geo.size.height*0.075))}
            }.frame(width:geo.size.width,height:geo.size.height)
        }
    }
    @ViewBuilder var suggestions:some View {
        if app.selected != nil {
            chip("globe","Research",0x347F9C){app.mode = .research;app.keyboardFocus+=1}
            chip("square.and.pencil","Write",0xAA7246){app.mode = .canvas;app.keyboardFocus+=1}
            chip("waveform","Talk",0x7368BA){app.panel = .live}
        } else {
            chip("function","Calculate",0x347F9C){app.mode = .calculate;app.keyboardFocus+=1}
            chip("doc.text","Read a file",0xAA7246){app.panel = .documents}
            chip("paintbrush","Appearance",0x7368BA){app.panel = .theme}
        }
    }
    func chip(_ icon:String,_ title:String,_ color:Int,action:@escaping()->Void)->some View{
        Button(action:action){
            HStack(spacing:8) {
                Image(systemName:icon).font(.system(size:15,weight:.medium)).foregroundStyle(Ink(UInt32(color)).color)
                Text(L(title)).font(.system(size:14,weight:.medium))
            }
            .lineLimit(1)
            .padding(.horizontal,15)
            .frame(minHeight:Platform.desktop ? 39:43)
            .background(.primary.opacity(0.022),in:Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.115)))
        }.buttonStyle(.plain)
    }
}
struct DepthPicker:View {
    @Environment(Session.self) var app
    var body:some View {
        @Bindable var app=app
        EffortScale(selection:$app.prefs.depth,title:L("Thinking depth"),values:["Auto","Low","Medium","High","Max"].map(L),accent:app.prefs.theme.accent.color)
    }
}

struct TranscriptView:View {
    @Environment(Session.self) var app
    @State private var following=true
    @State private var showDown=false
    var body:some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing:24) {
                    if app.hasOlder {
                        Button(L("Load earlier messages")){Task{await app.older()}}.buttonStyle(.borderless)
                    }
                    ForEach(app.messages) {msg in MessageCell(message:msg).id(msg.id)}
                    if app.running {
                        VStack(alignment:.leading,spacing:9) {
                            if !app.response.isEmpty {
                                RichText(value:app.response,streaming:true)
                            }
                            if app.response.isEmpty || !app.notices.isEmpty {
                                HStack(spacing:9){
                                    ProgressView().controlSize(.small)
                                    Text(app.phase).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                                }.accessibilityElement(children:.combine)
                            }
                            if app.prefs.theme.showToolActivity, let latest=app.notices.last {Text(latest).font(.caption).foregroundStyle(.secondary)}
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                    Color.clear.frame(height:2).id("end")
                        .onAppear{following=true;showDown=false}.onDisappear{showDown=true}
                }
                .padding(.horizontal,Platform.desktop ? 26:19)
                .padding(.top,15).padding(.bottom,3)
                .frame(maxWidth:app.prefs.theme.contentWidth)
                .frame(maxWidth:.infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(DragGesture(minimumDistance:12).onChanged { value in
                if value.translation.height>10 {following=false}
            })
            .overlay(alignment:.bottomTrailing) {
                if showDown && !following {
                    IconButton(icon:"arrow.down",label:"Latest message"){following=true;proxy.scrollTo("end",anchor:.bottom)}
                        .chatSurface(app.prefs.theme,radius:23).padding(15)
                }
            }
            .onAppear{proxy.scrollTo(app.focusedMessage ?? "end",anchor:.bottom)}
            .onChange(of:app.focusedMessage){_,id in if let id {following=false;proxy.scrollTo(id,anchor:.center)}}
            .onChange(of:app.current.id){_,_ in following=true;proxy.scrollTo("end",anchor:.bottom)}
            .onChange(of:app.messages.last?.id){_,_ in
                if app.messages.last?.role=="user" {following=true}
                if following {proxy.scrollTo("end",anchor:.bottom)}
            }
            .onChange(of:app.response.utf8.count){_,_ in if following{proxy.scrollTo("end",anchor:.bottom)}}
        }
    }
}
