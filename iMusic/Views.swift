import SwiftUI
import UIKit

let accentBlue = Color(red: 0.04, green: 0.52, blue: 1.0)

struct ArtworkView: View {
    let url: String?
    var size: CGFloat = 52
    var radius: CGFloat = 8
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "music.note").foregroundColor(.white)
            if let image = image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .onAppear {
            guard image == nil, let s = url, let u = URL(string: s) else { return }
            ImageCache.shared.image(u) { image = $0 }
        }
    }
}

struct TrackRow: View {
    let track: Track
    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: track.artwork)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(.body).lineLimit(1)
                Text(track.artist).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer()
            Text(track.isYouTube ? "YouTube" : (track.isRadio ? "Radio" : "Audio"))
                .font(.caption2).fontWeight(.semibold)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(accentBlue.opacity(0.15)).foregroundColor(accentBlue)
                .clipShape(Capsule())
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct HomeView: View {
    @ObservedObject var store = Store.shared
    @State private var trending: [Track] = []
    @State private var loaded = false
    let categories = ["Punjabi Songs", "Bollywood Hits", "Romantic Songs", "Hindi Songs",
                      "Lo-fi", "Sidhu Moose Wala", "Arijit Singh", "Diljit Dosanjh"]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Home").font(.largeTitle).fontWeight(.bold)
                if !store.history.isEmpty {
                    section("Recently Played", store.history)
                }
                section("Trending Now", trending)
                Text("Browse").font(.title2).fontWeight(.bold)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(categories, id: \.self) { c in
                        NavigationLink(destination: SearchView(initialQuery: c)) {
                            ZStack(alignment: .bottomLeading) {
                                LinearGradient(colors: [.blue, .purple, .pink],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
                                Text(c).font(.headline).foregroundColor(.white).padding(12)
                            }
                            .frame(height: 92).clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 150)
        }
        .onAppear {
            guard !loaded else { return }; loaded = true
            API.searchAudius("punjabi") { trending = $0 }
        }
    }
    func section(_ title: String, _ tracks: [Track]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title2).fontWeight(.bold)
            ForEach(Array(tracks.prefix(8))) { t in
                Button { Player.shared.play(t, queue: tracks) } label: { TrackRow(track: t) }
                    .buttonStyle(.plain)
            }
        }
    }
}

struct SearchView: View {
    var initialQuery = ""
    @ObservedObject var store = Store.shared
    @AppStorage("jamendoId") var jamendoId = ""
    @AppStorage("ytKey") var ytKey = ""
    @AppStorage("ytToken") var ytToken = ""
    @State private var query = ""
    @State private var results: [Track] = []
    @State private var loading = false
    @State private var status: String?
    @State private var work: DispatchWorkItem?
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField("Songs, artists, lyrics", text: $query, onCommit: { run(query) })
                    .autocapitalization(.none)
                    .onChange(of: query) { _ in debounce() }
                if !query.isEmpty {
                    Button { query = ""; results = [] } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                    }
                }
            }
            .padding(12)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 16).padding(.top, 8)
            if let status = status {
                Text(status).font(.footnote).foregroundColor(.secondary)
                    .padding(.horizontal, 16).padding(.top, 8)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if loading { ProgressView().padding() }
                    if results.isEmpty && query.isEmpty && !store.recentSearches.isEmpty {
                        Text("Recent Searches").font(.headline).padding(.vertical, 8)
                        ForEach(store.recentSearches, id: \.self) { q in
                            Button { query = q; run(q) } label: {
                                HStack { Image(systemName: "clock"); Text(q); Spacer() }
                                    .padding(.vertical, 8)
                            }.buttonStyle(.plain)
                        }
                    }
                    ForEach(results) { t in
                        Button {
                            store.addSearch(query)
                            Player.shared.play(t, queue: API.related(seed: t, pool: results))
                        } label: { TrackRow(track: t) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Play Next") { Player.shared.queue.insert(t, at: min(Player.shared.index + 1, Player.shared.queue.count)) }
                            Button(store.isFavourite(t) ? "Remove from Favourites" : "Add to Favourites") { store.toggleFavourite(t) }
                            if !t.isYouTube { Button("Download") { Player.shared.download(t) } }
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 150)
            }
        }
        .onAppear {
            if query.isEmpty && !initialQuery.isEmpty { query = initialQuery; run(initialQuery) }
        }
    }
    func debounce() {
        work?.cancel()
        let q = query
        guard q.count >= 2 else { return }
        let item = DispatchWorkItem { run(q) }
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: item)
    }
    func run(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return }
        loading = true; status = nil
        API.searchAll(q, jamendoId: jamendoId, ytKey: ytKey, ytToken: ytToken) { tracks, err in
            loading = false; results = tracks; status = err
            if tracks.isEmpty && err == nil { status = "No songs found. Try another spelling." }
        }
    }
}

struct LibraryView: View {
    @ObservedObject var store = Store.shared
    @State private var newPlaylist = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Library").font(.largeTitle).fontWeight(.bold)
                NavigationLink(destination: SettingsView()) {
                    row("gearshape", "Settings")
                }
                section("Favourites", store.favourites)
                section("Downloads", store.downloads)
                section("History", store.history)
                Text("Playlists").font(.title2).fontWeight(.bold)
                HStack {
                    TextField("New playlist name", text: $newPlaylist)
                        .textFieldStyle(.roundedBorder)
                    Button("Create") {
                        guard !newPlaylist.isEmpty else { return }
                        store.playlists.append(Playlist(name: newPlaylist)); newPlaylist = ""
                        store.savePlaylists()
                    }.foregroundColor(accentBlue)
                }
                ForEach(store.playlists) { p in
                    VStack(alignment: .leading) {
                        Text(p.name).font(.headline)
                        Text("\(p.tracks.count) songs").font(.caption).foregroundColor(.secondary)
                        ForEach(p.tracks) { t in
                            Button { Player.shared.play(t, queue: p.tracks) } label: { TrackRow(track: t) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 150)
        }
    }
    func row(_ icon: String, _ title: String) -> some View {
        HStack { Image(systemName: icon).foregroundColor(accentBlue); Text(title); Spacer()
            Image(systemName: "chevron.right").foregroundColor(.secondary) }
            .padding(.vertical, 10)
    }
    func section(_ title: String, _ tracks: [Track]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title2).fontWeight(.bold)
            if tracks.isEmpty { Text("Nothing here yet.").foregroundColor(.secondary) }
            ForEach(Array(tracks.prefix(20))) { t in
                Button { Player.shared.play(t, queue: tracks) } label: { TrackRow(track: t) }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if title == "Downloads" { Button("Delete Download") { store.deleteDownload(t) } }
                    }
            }
        }
    }
}

struct RadioView: View {
    @State private var stations: [Track] = []
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                Text("Radio").font(.largeTitle).fontWeight(.bold).padding(.bottom, 8)
                ForEach(stations) { t in
                    Button { Player.shared.play(t, queue: stations) } label: { TrackRow(track: t) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 150)
        }
        .onAppear { if stations.isEmpty { API.searchRadio("punjabi radio") { stations = $0 } } }
    }
}
