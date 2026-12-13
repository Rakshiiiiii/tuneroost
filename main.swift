import AppKit
import SwiftUI
import AVKit
import Carbon

struct Channel: Codable, Identifiable, Hashable {
    let id, name, country, quality, url: String
    let categories: [String]
    let preferred: Bool
    let headers: [String: String]
    var region: String { Locale.current.localizedString(forRegionCode: country) ?? country }
    var hd: Bool { Int(quality.dropLast()) ?? 0 >= 720 || id.hasSuffix("@HD") || id.hasSuffix("@UHD") }
    var nativeStream: Bool { url.hasPrefix("https://") || url.hasPrefix("http://") }
}
enum Shelf: String, CaseIterable {
    case all = "All channels", languages = "My languages", favourites = "Favourites", recent = "Recently watched"
    var symbol: String {
        switch self { case .all: return "dot.radiowaves.left.and.right"; case .languages: return "globe"; case .favourites: return "star"; case .recent: return "clock" }
    }
}
final class Library: ObservableObject {
    let channels: [Channel]
    let lookup: [String:Channel]
    let categories: [String]
    let player = AVPlayer()
    @Published var shelf = Shelf.all { didSet { filter() } }
    @Published var category = "All categories" { didSet { filter() } }
    @Published var query = "" { didSet { filter() } }
    @Published var hdOnly = false { didSet { filter() } }
    @Published var results = [Channel]()
    @Published var current: Channel?
    @Published var favourites: Set<String>
    @Published var history: [String]
    @Published var full = false
    @Published var status = "Connecting"
    weak var window: NSWindow?
    private var playbackObserver: NSKeyValueObservation?
    private var itemObserver: NSKeyValueObservation?
    init() {
        let file = Bundle.main.url(forResource:"catalog",withExtension:"json")!
        channels = (try? JSONDecoder().decode([Channel].self,from:Data(contentsOf:file))) ?? []
        lookup = Dictionary(uniqueKeysWithValues:channels.map { ($0.id,$0) })
        categories = Array(Set(channels.flatMap(\.categories))).sorted()
        favourites = Set(UserDefaults.standard.stringArray(forKey:"favouriteIDs") ?? [])
        history = UserDefaults.standard.stringArray(forKey:"recentIDs") ?? []
        filter()
        playbackObserver = player.observe(\.timeControlStatus, options:[.new]) { [weak self] _,_ in DispatchQueue.main.async { self?.updateStatus() } }
    }
    func filter() {
        let base = shelf == .recent ? history.compactMap { lookup[$0] } : channels
        let term=query.trimmingCharacters(in:.whitespacesAndNewlines)
        results=base.filter { c in
            (shelf != .languages || c.preferred) && (shelf != .favourites || favourites.contains(c.id)) &&
            (category == "All categories" || c.categories.contains(category)) && (!hdOnly || c.hd) &&
            (term.isEmpty || c.name.localizedCaseInsensitiveContains(term) || c.country.caseInsensitiveCompare(term) == .orderedSame || c.region.localizedCaseInsensitiveContains(term))
        }
    }
    func navigate(_ to:Shelf) {
        query=""; category="All categories"; hdOnly=false; shelf=to
    }
    func favourite(_ c:Channel) {
        if favourites.remove(c.id) == nil { favourites.insert(c.id) }
        UserDefaults.standard.set(Array(favourites),forKey:"favouriteIDs"); filter()
    }
    func updateStatus() {
        guard let current else { return }
        if !current.nativeStream {status="External player required"; return}
        if player.currentItem?.status == .failed { status="Stream unavailable"; return }
        switch player.timeControlStatus {
        case .playing: status="On air"
        case .paused: status=player.currentItem?.status == .readyToPlay ? "Paused" : "Connecting"
        default: status="Connecting"
        }
    }
    func play(_ c:Channel) {
        current=c; window?.title="TuneRoost — " + c.name
        status="Connecting"; itemObserver=nil
        guard c.nativeStream, let url=URL(string:c.url) else { player.replaceCurrentItem(with:nil); status="External player required"; return }
        let item=AVPlayerItem(asset: AVURLAsset(url:url,options:c.headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey":c.headers]))
        itemObserver=item.observe(\.status,options:[.new]) { [weak self] _,_ in DispatchQueue.main.async { self?.updateStatus() } }
        player.replaceCurrentItem(with:item); player.play()
        history.removeAll { $0==c.id }; history.insert(c.id,at:0); history=Array(history.prefix(100))
        UserDefaults.standard.set(history,forKey:"recentIDs"); if shelf == .recent { filter() }
    }
    func preset(_ up:Bool) { let index = up ? 0 : 1; if channels.indices.contains(index) { play(channels[index]) } }
    func fullscreen() { window?.toggleFullScreen(nil) }
    func minimize() { window?.miniaturize(nil) }
    func external(_ c:Channel) { if let url=URL(string:c.url) { let panel=NSOpenPanel(); panel.directoryURL=URL(fileURLWithPath:"/Applications"); panel.allowedContentTypes=[.application]; panel.prompt="Open stream"; if panel.runModal() == .OK, let app=panel.url { NSWorkspace.shared.open([url],withApplicationAt:app,configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil) } } }
}

let ink=Color(red:0.052,green:0.076,blue:0.090)
let panel=Color(red:0.088,green:0.118,blue:0.137)
let accent=Color(red:0.47,green:0.89,blue:0.77)
let soft=Color.white.opacity(0.64)
struct VideoSurface:NSViewRepresentable {
    let player:AVPlayer
    func makeNSView(context:Context)->AVPlayerView { let v=AVPlayerView();v.player=player;v.controlsStyle = .floating; v.showsFullScreenToggleButton=false; v.allowsPictureInPicturePlayback=true;return v }
    func updateNSView(_ nsView:AVPlayerView,context:Context){}
}
struct Control:View {
    let title:String, icon:String
    var active=false
    let action:()->Void
    var body:some View { Button(action:action){ Label(title,systemImage:icon).font(.system(size:12,weight:.semibold)).padding(.horizontal,12).frame(height:32).foregroundStyle(active ? ink : .white).background(active ? accent : Color.white.opacity(0.085),in:Capsule()) }.buttonStyle(.plain) }
}
struct LibraryView:View {
    @ObservedObject var m:Library
    @FocusState var searching:Bool
    var body:some View {
        VStack(spacing:0) {
            if !m.full { header; Divider() }
            if m.full {
                ZStack(alignment:.topTrailing) { Color.black; VideoSurface(player:m.player); Control(title:"Exit fullscreen",icon:"arrow.down.right.and.arrow.up.left"){m.fullscreen()}.padding(18) }
            } else {
                HStack(alignment:.top,spacing:0) {
                    watch.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                    Divider()
                    directory.frame(width:350)
                }
            }
        }.background(ink).foregroundStyle(.white).preferredColorScheme(.dark)
        .onReceive(NotificationCenter.default.publisher(for:NSNotification.Name("MyTVSearch"))){_ in searching=true}
    }
    var header:some View {
        HStack(spacing:12) {
            Image(systemName:"play.tv.fill").font(.system(size:25)).foregroundStyle(accent)
            Text("TuneRoost").font(.system(size:25,weight:.bold,design:.rounded))
            Spacer()
            ForEach(Shelf.allCases,id:\.self){s in Control(title:s.rawValue,icon:s.symbol,active:m.shelf==s){m.navigate(s)} }
        }.padding(.horizontal,24).frame(height:66)
    }
    var watch:some View {
        GeometryReader { bounds in
            let compact = bounds.size.height < 580
            VStack(alignment: .leading, spacing: compact ? 6 : 12) {
                HStack { Text("Now playing").font(.headline).foregroundStyle(soft); Spacer()
                    Control(title:"Minimize",icon:"minus"){m.minimize()}
                    Control(title:"Fullscreen",icon:"arrow.up.left.and.arrow.down.right"){m.fullscreen()}
                }
                // Let the window size the video. Hover controls must never resize the layout.
                Color.black
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay { VideoSurface(player: m.player) }
                    .overlay {
                    if m.status=="Stream unavailable" || m.status=="External player required" {
                        VStack(spacing:12) {Text(m.status).font(.headline)
                            if let c=m.current {
                                if c.nativeStream {Control(title:"Retry stream",icon:"arrow.clockwise"){m.play(c)}}
                                Control(title:"Open in another player",icon:"arrow.up.forward.app"){m.external(c)}
                            }
                        }.padding(16).background(.black.opacity(0.85),in:RoundedRectangle(cornerRadius:12))
                    }
                }.clipShape(RoundedRectangle(cornerRadius:12))
                if let c=m.current {
                    HStack { Circle().fill(m.status=="On air" ? accent : .orange).frame(width:7,height:7); Text(m.status.uppercased()).font(.caption.bold()).tracking(1.1).foregroundStyle(accent); Spacer() }
                    HStack { Text(c.name).font(.system(size:compact ? 21 : 30,weight:.bold,design:.rounded)).lineLimit(1).help(c.name); Spacer()
                        Button { m.favourite(c) } label:{Image(systemName:m.favourites.contains(c.id) ? "star.fill":"star").font(.title2).foregroundStyle(accent).padding(8)}.buttonStyle(.plain).accessibilityLabel(m.favourites.contains(c.id) ? "Remove from favourites":"Add to favourites").help("Toggle favourite")
                    }
                    Text(([c.region]+c.categories+[c.quality]).filter{!$0.isEmpty}.joined(separator:"   ·   ")).lineLimit(1).font(.subheadline).foregroundStyle(soft)
                }
                if !compact {
                    Divider().padding(.vertical, 3)
                    Text("Channel shortcuts").font(.headline)
                }
                HStack { preset("P+","Preset 1","⌃⌥↑",true);preset("P−","Preset 2","⌃⌥↓",false) }
            }.padding(compact ? 12 : 22)
        }
    }
    func preset(_ key:String,_ title:String,_ shortcut:String,_ up:Bool)->some View {
        Button{m.preset(up)} label:{HStack(spacing:8){Text(key).font(.system(size:13,weight:.bold,design:.monospaced)).foregroundStyle(accent);Text(title).font(.system(size:13,weight:.semibold));Spacer(minLength:0);Text(shortcut).font(.caption).foregroundStyle(soft)}.padding(12).background(panel,in:RoundedRectangle(cornerRadius:9))}.buttonStyle(.plain)
    }
    var directory:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack { Text(m.shelf.rawValue).font(.system(size:21,weight:.bold));Spacer();Text(m.results.count.formatted()).font(.system(.subheadline,design:.monospaced)).foregroundStyle(accent) }
            HStack {Image(systemName:"magnifyingglass");TextField("Search channels or countries",text:$m.query).textFieldStyle(.plain).focused($searching);if !m.query.isEmpty{Button{m.query=""}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain)}}.padding(9).background(Color.white.opacity(0.065),in:RoundedRectangle(cornerRadius:7))
            HStack {Picker("Category",selection:$m.category){Text("All categories").tag("All categories"); ForEach(m.categories,id:\.self){Text($0).tag($0)}}.labelsHidden().accessibilityLabel("Category").frame(maxWidth:.infinity)
                Toggle("HD",isOn:$m.hdOnly).toggleStyle(.button).help("Show HD channels")
            }
            Divider()
            if m.results.isEmpty {Text(m.shelf == .favourites && m.favourites.isEmpty ? "Star a channel to save it here." : "No matching channels.").foregroundStyle(soft).padding(.top,12);Spacer()}
            else {
                ScrollView { LazyVStack(spacing:4) {ForEach(m.results){c in row(c)} } }
                .id(m.shelf.rawValue + m.category + m.query + String(m.hdOnly))
            }
        }.padding(16).background(panel)
    }
    func row(_ c:Channel)->some View {
        let selected=m.current?.id==c.id
        return HStack(spacing:8) {
            Button{m.play(c)} label:{
                HStack(spacing:10) {
                    Text(c.country).font(.system(size:10,weight:.bold,design:.monospaced)).foregroundStyle(selected ? accent : soft).frame(width:33,height:32).background(.white.opacity(0.055),in:RoundedRectangle(cornerRadius:6))
                    VStack(alignment:.leading,spacing:3){Text(c.name).font(.system(size:13,weight:.semibold)).lineLimit(1);Text(c.categories.joined(separator:" · ")).font(.caption).foregroundStyle(soft).lineLimit(1)}
                    Spacer(minLength:0)
                    if selected {Image(systemName:"waveform").foregroundStyle(accent)}
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button{m.favourite(c)}label:{Image(systemName:m.favourites.contains(c.id) ? "star.fill":"star").foregroundStyle(m.favourites.contains(c.id) ? accent : .gray).padding(4)}.buttonStyle(.plain).accessibilityLabel("Toggle favourite for "+c.name)
        }.padding(7).background(selected ? accent.opacity(0.12):.clear,in:RoundedRectangle(cornerRadius:7))
    }
}
final class Host:NSObject,NSApplicationDelegate,NSWindowDelegate {
    let model=Library()
    var window:NSWindow!
    var hotkeys=[EventHotKeyRef?]()
    func applicationDidFinishLaunching(_ n:Notification) {
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:1160,height:790),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window=w;model.window=w;w.minSize=NSSize(width:875,height:530);w.collectionBehavior.insert(.fullScreenPrimary);w.delegate=self;w.isReleasedWhenClosed=false
        w.appearance=NSAppearance(named:.darkAqua);w.backgroundColor=NSColor(ink);w.title="TuneRoost";w.contentView=NSHostingView(rootView:LibraryView(m:model));w.center()
        let menu=NSMenu()
        func submenu(_ title:String)->NSMenu {let item=NSMenuItem();menu.addItem(item);let sub=NSMenu(title:title);item.submenu=sub;return sub}
        func command(_ menu:NSMenu,_ title:String,_ action:Selector,_ key:String,_ mods:NSEvent.ModifierFlags = .command){let item=menu.addItem(withTitle:title,action:action,keyEquivalent:key);item.target=self;item.keyEquivalentModifierMask=mods}
        command(submenu("TuneRoost"),"Quit TuneRoost",#selector(quit),"q")
        let edit=submenu("Edit")
        for (title,action,key) in [("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {edit.addItem(withTitle:title,action:Selector(action),keyEquivalent:key)}
        let view=submenu("View");command(view,"Find Channel",#selector(find),"f");command(view,"Toggle Fullscreen",#selector(fullscreen),"f",[.control,.command]);command(view,"Minimize",#selector(minimize),"m");NSApp.mainMenu=menu
        var spec=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),{_,event,ptr in
            guard let event,let ptr else{return OSStatus(eventNotHandledErr)}
            var id=EventHotKeyID();let code=GetEventParameter(event,UInt32(kEventParamDirectObject),UInt32(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id)
            guard code==noErr,id.signature==0x4d795456 else{return OSStatus(eventNotHandledErr)}
            Unmanaged<Host>.fromOpaque(ptr).takeUnretainedValue().model.preset(id.id==1);return noErr
        },1,&spec,Unmanaged.passUnretained(self).toOpaque(),nil)
        for (i,key) in [kVK_UpArrow,kVK_DownArrow].enumerated(){var ref:EventHotKeyRef?;RegisterEventHotKey(UInt32(key),UInt32(controlKey|optionKey),EventHotKeyID(signature:0x4d795456,id:UInt32(i+1)),GetApplicationEventTarget(),0,&ref);hotkeys.append(ref)}
        NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak self] event in
            let flags=event.modifierFlags.intersection([.control,.option,.command,.shift])
            if flags == [.control,.option] && [kVK_UpArrow,kVK_DownArrow].contains(Int(event.keyCode)){if !event.isARepeat{self?.model.preset(Int(event.keyCode)==kVK_UpArrow)};return nil}
            if event.keyCode==53,self?.model.full==true {self?.model.fullscreen();return nil}
            return event
        }
        w.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true);model.preset(true)
    }
    func windowWillEnterFullScreen(_ n:Notification){model.full=true}
    func windowWillExitFullScreen(_ n:Notification){model.full=false}
    func windowDidFailToEnterFullScreen(_ window:NSWindow){model.full=false}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
    @objc func fullscreen(){model.fullscreen()}
    @objc func minimize(){model.minimize()}
    @objc func find(){if model.full {model.fullscreen()};NotificationCenter.default.post(name:.init("MyTVSearch"),object:nil)}
    @objc func quit(){NSApp.terminate(nil)}
}
let app=NSApplication.shared
app.setActivationPolicy(.regular)
let host=Host()
app.delegate=host
app.run()
