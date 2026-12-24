import SwiftUI

struct ContentView: View {
    @ObservedObject var player = Player.shared
    @AppStorage("appearance") var appearance = AppearanceMode.system.rawValue
    @State private var tab = 0
    @State private var dragX: CGFloat?
    let tabs = [("Home", "house.fill"), ("Radio", "dot.radiowaves.left.and.right"),
                ("Library", "music.note.list"), ("Search", "magnifyingglass")]
    var scheme: ColorScheme? {
        appearance == "Dark" ? .dark : (appearance == "Light" ? .light : nil)
    }
    var body: some View {
        NavigationView {
            ZStack(alignment: .bottom) {
                Group {
                    switch tab {
                    case 0: HomeView()
                    case 1: RadioView()
                    case 2: LibraryView()
                    default: SearchView()
                    }
                }
                .navigationBarHidden(true)
                VStack(spacing: 8) {
                    if let yt = player.youtubeTrack {
                        YouTubeSheet(track: yt)
                    } else if player.current != nil {
                        MiniPlayer()
                    }
                    bubbleNav
                }
                .padding(.bottom, 10)
            }
            .sheet(isPresented: $player.showPlayer) { PlayerView() }
            .alert(item: Binding(get: { player.message.map { Msg(text: $0) } },
                                 set: { _ in player.message = nil })) { m in
                Alert(title: Text(m.text), dismissButton: .default(Text("OK")))
            }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(scheme)
        .accentColor(accentBlue)
    }
    struct Msg: Identifiable { let id = UUID(); let text: String }

    // Liquid Glass bubble: drag follows finger 1:1, lens magnifies icons under it.
    var bubbleNav: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let slot = w / CGFloat(tabs.count)
            let centre = dragX ?? (slot * CGFloat(tab) + slot / 2)
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.systemBackground).opacity(0.92))
                    .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
                // Lens bubble, larger than a tab while dragging
                Capsule()
                    .fill(Color.white.opacity(dragX == nil ? 0.35 : 0.18))
                    .overlay(Capsule().stroke(
                        LinearGradient(colors: [.cyan, .purple, .pink, .orange],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: dragX == nil ? 0.5 : 1.6))
                    .frame(width: slot * (dragX == nil ? 0.94 : 1.34),
                           height: dragX == nil ? 54 : 72)
                    .offset(x: min(max(centre - slot * (dragX == nil ? 0.47 : 0.67), -8),
                                   w - slot * (dragX == nil ? 0.94 : 1.34) + 8),
                            y: dragX == nil ? 5 : -4)
                    .animation(dragX == nil ? .spring(response: 0.32, dampingFraction: 0.78) : nil,
                               value: centre)
                HStack(spacing: 0) {
                    ForEach(Array(tabs.enumerated()), id: \.offset) { i, t in
                        let dist = abs(centre - (slot * CGFloat(i) + slot / 2)) / slot
                        let scale = dragX == nil ? (tab == i ? 1.08 : 1.0)
                                                 : max(1.0, 1.55 - dist * 0.75)
                        VStack(spacing: 2) {
                            Image(systemName: t.1).font(.system(size: 20))
                            Text(t.0).font(.caption2)
                        }
                        .foregroundColor((dragX == nil ? tab == i : dist < 0.5) ? accentBlue : .secondary)
                        .scaleEffect(scale)
                        .frame(width: slot, height: 64)
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) { tab = i } }
                    }
                }
            }
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { v in dragX = min(max(v.location.x, slot / 2), w - slot / 2) }
                .onEnded { v in
                    let i = min(max(Int(v.location.x / slot), 0), tabs.count - 1)
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        tab = i; dragX = nil
                    }
                })
        }
        .frame(height: 64)
        .padding(.horizontal, 14)
    }
}
