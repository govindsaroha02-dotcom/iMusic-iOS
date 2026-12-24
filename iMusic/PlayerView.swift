import SwiftUI
import WebKit
import AVKit

func fmt(_ s: Double) -> String {
    guard s.isFinite, s >= 0 else { return "0:00" }
    return String(format: "%d:%02d", Int(s) / 60, Int(s) % 60)
}

struct MiniPlayer: View {
    @ObservedObject var player = Player.shared
    var body: some View {
        if let t = player.current {
            HStack(spacing: 12) {
                ArtworkView(url: t.artwork, size: 44, radius: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.title).font(.subheadline).fontWeight(.semibold).lineLimit(1)
                    Text(t.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title3)
                }
                Button { player.next() } label: { Image(systemName: "forward.fill") }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Color(.systemBackground).opacity(0.92))
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
            .padding(.horizontal, 12)
            .onTapGesture { if player.youtubeTrack == nil { player.showPlayer = true } }
        }
    }
}

struct PlayerView: View {
    @ObservedObject var player = Player.shared
    @ObservedObject var store = Store.shared
    @State private var lyrics: String?
    @State private var showLyrics = false
    @State private var scrub: Double?
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let t = player.current {
                VStack(spacing: 22) {
                    Capsule().fill(Color.white.opacity(0.35)).frame(width: 42, height: 5)
                    ArtworkView(url: t.artwork, size: 320, radius: 18)
                        .scaleEffect(player.isPlaying ? 1.0 : 0.92)
                        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: player.isPlaying)
                    VStack(spacing: 4) {
                        Text(t.title).font(.title3).fontWeight(.bold).foregroundColor(.white)
                            .multilineTextAlignment(.center).lineLimit(2)
                        Text(t.artist).foregroundColor(.white.opacity(0.65)).lineLimit(1)
                    }
                    VStack(spacing: 6) {
                        Slider(value: Binding(
                            get: { scrub ?? player.position },
                            set: { scrub = $0 }),
                               in: 0...max(player.duration, 1),
                               onEditingChanged: { editing in
                                   if !editing, let s = scrub { player.seek(s); scrub = nil }
                               })
                        .accentColor(.white)
                        HStack {
                            Text(fmt(scrub ?? player.position))
                            Spacer()
                            Text("-" + fmt(max(player.duration - (scrub ?? player.position), 0)))
                        }
                        .font(.caption).foregroundColor(.white.opacity(0.65))
                    }
                    HStack(spacing: 34) {
                        Button { player.shuffle.toggle() } label: {
                            Image(systemName: "shuffle")
                                .foregroundColor(player.shuffle ? accentBlue : .white.opacity(0.7))
                        }
                        Button { player.previous() } label: {
                            Image(systemName: "backward.fill").font(.title).foregroundColor(.white)
                        }
                        Button { player.toggle() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 52)).foregroundColor(.white)
                        }
                        Button { player.next() } label: {
                            Image(systemName: "forward.fill").font(.title).foregroundColor(.white)
                        }
                        Button { player.repeatOne.toggle() } label: {
                            Image(systemName: "repeat")
                                .foregroundColor(player.repeatOne ? accentBlue : .white.opacity(0.7))
                        }
                    }
                    HStack(spacing: 36) {
                        Button { store.toggleFavourite(t) } label: {
                            Image(systemName: store.isFavourite(t) ? "heart.fill" : "heart")
                                .foregroundColor(store.isFavourite(t) ? accentBlue : .white)
                        }
                        Button {
                            showLyrics.toggle()
                            if lyrics == nil { API.lyrics(title: t.title, artist: t.artist) { lyrics = $0 ?? "Lyrics not found." } }
                        } label: { Image(systemName: "text.quote").foregroundColor(.white) }
                        if !t.isYouTube {
                            Button { player.download(t) } label: {
                                Image(systemName: "arrow.down.circle").foregroundColor(.white)
                            }
                        }
                    }
                    .font(.title3)
                    if showLyrics {
                        ScrollView { Text(lyrics ?? "Loading lyrics…")
                            .foregroundColor(.white).multilineTextAlignment(.center) }
                            .frame(maxHeight: 180)
                    }
                    Spacer()
                }
                .padding(.horizontal, 28).padding(.top, 14)
            }
        }
    }
}

// Official YouTube embed, video always visible. PiP via AVPictureInPictureController
// is not available for WKWebView embeds; the visible in-app mini sheet stays on
// screen instead, and playback pauses when the app leaves the foreground.
struct YouTubeSheet: View {
    let track: Track
    @ObservedObject var player = Player.shared
    @State private var mini = false
    var body: some View {
        VStack(spacing: 0) {
            if !mini {
                HStack {
                    Button { mini = true } label: { Image(systemName: "chevron.down") }
                    Spacer()
                    Text("YouTube").font(.caption).fontWeight(.semibold).foregroundColor(accentBlue)
                    Spacer()
                    Button { player.closeYouTube() } label: { Image(systemName: "xmark") }
                }
                .padding(14)
            }
            YouTubeWebView(videoId: track.youtubeId ?? "", playing: player.isPlaying) {
                player.next(auto: true)
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: mini ? 12 : 16))
            if !mini {
                VStack(spacing: 4) {
                    Text(track.title).font(.headline).multilineTextAlignment(.center).lineLimit(2)
                    Text(track.artist).foregroundColor(.secondary)
                }
                .padding(14)
                HStack(spacing: 40) {
                    Button { player.previous() } label: { Image(systemName: "backward.fill").font(.title2) }
                    Button { player.toggle() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 40))
                    }
                    Button { player.next() } label: { Image(systemName: "forward.fill").font(.title2) }
                }
                .padding(.bottom, 24)
            } else {
                HStack {
                    Text(track.title).font(.caption).lineLimit(1)
                    Spacer()
                    Button { player.toggle() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    }
                    Button { mini = false } label: { Image(systemName: "chevron.up") }
                    Button { player.closeYouTube() } label: { Image(systemName: "xmark") }
                }
                .padding(10)
            }
        }
        .background(Color(.systemBackground).opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
        .padding(.horizontal, mini ? 12 : 8)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: mini)
    }
}

struct YouTubeWebView: UIViewRepresentable {
    let videoId: String
    let playing: Bool
    var onEnded: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onEnded: onEnded) }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(context.coordinator, name: "yt")
        let web = WKWebView(frame: .zero, configuration: config)
        web.scrollView.isScrollEnabled = false
        web.isOpaque = false
        load(web)
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {
        if context.coordinator.videoId != videoId { load(web) }
        context.coordinator.videoId = videoId
        web.evaluateJavaScript(playing ? "playVideo()" : "pauseVideo()", completionHandler: nil)
    }
    private func load(_ web: WKWebView) {
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>body{margin:0;background:#000}iframe{width:100%;height:100%;border:0}</style></head>
        <body><div id="p"></div>
        <script src="https://www.youtube.com/iframe_api"></script>
        <script>
        var player;
        function onYouTubeIframeAPIReady(){
          player=new YT.Player('p',{videoId:'\(videoId)',
            playerVars:{playsinline:1,rel:0,origin:'https://com.govind.iMusic'},
            events:{onReady:function(e){e.target.playVideo()},
                    onStateChange:function(e){if(e.data==0){window.webkit.messageHandlers.yt.postMessage('ended')}}}});
        }
        function playVideo(){if(player&&player.playVideo)player.playVideo()}
        function pauseVideo(){if(player&&player.pauseVideo)player.pauseVideo()}
        </script></body></html>
        """
        web.loadHTMLString(html, baseURL: URL(string: "https://com.govind.iMusic"))
    }
    final class Coordinator: NSObject, WKScriptMessageHandler {
        var videoId = ""
        let onEnded: () -> Void
        init(onEnded: @escaping () -> Void) { self.onEnded = onEnded }
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            if (message.body as? String) == "ended" { DispatchQueue.main.async { self.onEnded() } }
        }
    }
}
