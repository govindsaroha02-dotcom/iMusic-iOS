import Foundation
import AVFoundation
import MediaPlayer
import UIKit

final class Player: NSObject, ObservableObject {
    static let shared = Player()
    @Published var current: Track?
    @Published var queue: [Track] = []
    @Published var index = 0
    @Published var isPlaying = false
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var shuffle = false
    @Published var repeatOne = false
    @Published var showPlayer = false
    @Published var youtubeTrack: Track?
    @Published var message: String?

    private var av: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var timer: Timer?

    override init() {
        super.init()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        setupRemote()
        restore()
    }

    func play(_ track: Track, queue newQueue: [Track]) {
        if track.isYouTube {
            stopAudio()
            current = track; queue = newQueue
            index = newQueue.firstIndex(of: track) ?? 0
            youtubeTrack = track; isPlaying = true
            save(); return
        }
        youtubeTrack = nil
        queue = newQueue.isEmpty ? [track] : newQueue
        index = queue.firstIndex(of: track) ?? 0
        start(track)
    }

    private func start(_ track: Track) {
        guard let s = track.streamURL, let url = URL(string: s) else {
            message = "This song could not play. Tap play to retry."; return
        }
        stopAudio(keepCurrent: true)
        current = track
        let item = AVPlayerItem(url: url)
        av = AVPlayer(playerItem: item)
        av?.automaticallyWaitsToMinimizeStalling = true
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            if self.repeatOne { self.seek(0); self.av?.play() } else { self.next(auto: true) }
        }
        timeObserver = av?.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 2), queue: .main) { [weak self] t in
            guard let self = self else { return }
            self.position = t.seconds.isFinite ? t.seconds : 0
            if let d = self.av?.currentItem?.duration.seconds, d.isFinite { self.duration = d }
            self.updateNowPlaying()
        }
        av?.play(); isPlaying = true
        duration = track.duration; position = 0
        updateNowPlaying(); save()
        Store.shared.addHistory(track)
    }

    func toggle() {
        if youtubeTrack != nil { isPlaying.toggle(); return }
        guard av != nil else { if let c = current { start(c) }; return }
        if isPlaying { av?.pause() } else { av?.play() }
        isPlaying.toggle(); updateNowPlaying()
    }
    func seek(_ seconds: Double) {
        av?.seek(to: CMTime(seconds: seconds, preferredTimescale: 2))
        position = seconds
    }
    func next(auto: Bool = false) {
        guard !queue.isEmpty else { return }
        var n = index + 1
        if shuffle && queue.count > 1 { n = Int.random(in: 0..<queue.count) }
        if n >= queue.count { if auto { isPlaying = false; return }; n = 0 }
        index = n; play(queue[n], queue: queue)
    }
    func previous() {
        guard !queue.isEmpty else { return }
        if position > 3 && youtubeTrack == nil { seek(0); return }
        index = (index - 1 + queue.count) % queue.count
        play(queue[index], queue: queue)
    }
    func closeYouTube() { youtubeTrack = nil; isPlaying = false; save() }

    private func stopAudio(keepCurrent: Bool = false) {
        if let o = timeObserver { av?.removeTimeObserver(o); timeObserver = nil }
        if let o = endObserver { NotificationCenter.default.removeObserver(o); endObserver = nil }
        av?.pause(); av = nil
        if !keepCurrent { isPlaying = false }
    }

    func download(_ track: Track) {
        guard !track.isYouTube, let s = track.streamURL, let url = URL(string: s) else {
            message = "Only audio songs can be downloaded."; return
        }
        message = "Downloading…"
        API.session.downloadTask(with: url) { [weak self] tmp, _, _ in
            guard let tmp = tmp else { DispatchQueue.main.async { self?.message = "Download failed." }; return }
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Downloads", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let name = track.title.filter { $0.isLetter || $0.isNumber || $0 == " " } + ".mp3"
            let dest = dir.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.moveItem(at: tmp, to: dest)
            var t = track; t.streamURL = dest.absoluteString; t.source = "Download"
            DispatchQueue.main.async { Store.shared.addDownload(t); self?.message = "Downloaded ✓" }
        }.resume()
    }

    private func setupRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in if self?.isPlaying == false { self?.toggle() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in if self?.isPlaying == true { self?.toggle() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in self?.next(); return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in self?.previous(); return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            if let e = e as? MPChangePlaybackPositionCommandEvent { self?.seek(e.positionTime) }
            return .success
        }
    }
    private func updateNowPlaying() {
        guard let t = current else { return }
        var info: [String: Any] = [MPMediaItemPropertyTitle: t.title, MPMediaItemPropertyArtist: t.artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        if let art = t.artwork, let url = URL(string: art) {
            ImageCache.shared.image(url) { img in
                guard let img = img else { return }
                var i = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                i[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                MPNowPlayingInfoCenter.default().nowPlayingInfo = i
            }
        }
    }
    private func save() {
        let d = UserDefaults.standard
        if let c = current, let data = try? JSONEncoder().encode(c) { d.set(data, forKey: "lastTrack") }
        if let data = try? JSONEncoder().encode(queue) { d.set(data, forKey: "lastQueue") }
        d.set(index, forKey: "lastIndex"); d.set(position, forKey: "lastPosition")
    }
    private func restore() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "lastTrack"), let t = try? JSONDecoder().decode(Track.self, from: data) {
            current = t; duration = t.duration; position = d.double(forKey: "lastPosition")
        }
        if let data = d.data(forKey: "lastQueue"), let q = try? JSONDecoder().decode([Track].self, from: data) {
            queue = q; index = d.integer(forKey: "lastIndex")
        }
    }
}

final class Store: ObservableObject {
    static let shared = Store()
    @Published var favourites: [Track] = []
    @Published var playlists: [Playlist] = []
    @Published var history: [Track] = []
    @Published var downloads: [Track] = []
    @Published var recentSearches: [String] = []
    private let d = UserDefaults.standard
    init() {
        favourites = load("favourites"); playlists = load("playlists")
        history = load("history"); downloads = load("downloads")
        recentSearches = d.stringArray(forKey: "recentSearches") ?? []
    }
    private func load<T: Decodable>(_ key: String) -> [T] {
        guard let data = d.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([T].self, from: data)) ?? []
    }
    private func save<T: Encodable>(_ v: [T], _ key: String) {
        if let data = try? JSONEncoder().encode(v) { d.set(data, forKey: key) }
    }
    func toggleFavourite(_ t: Track) {
        if let i = favourites.firstIndex(of: t) { favourites.remove(at: i) } else { favourites.insert(t, at: 0) }
        save(favourites, "favourites")
    }
    func isFavourite(_ t: Track) -> Bool { favourites.contains(t) }
    func addHistory(_ t: Track) {
        history.removeAll { $0.id == t.id }; history.insert(t, at: 0)
        history = Array(history.prefix(100)); save(history, "history")
    }
    func addDownload(_ t: Track) {
        downloads.removeAll { $0.id == t.id }; downloads.insert(t, at: 0); save(downloads, "downloads")
    }
    func deleteDownload(_ t: Track) {
        if let s = t.streamURL, let url = URL(string: s) { try? FileManager.default.removeItem(at: url) }
        downloads.removeAll { $0.id == t.id }; save(downloads, "downloads")
    }
    func addSearch(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return }
        recentSearches.removeAll { $0.lowercased() == q.lowercased() }
        recentSearches.insert(q, at: 0); recentSearches = Array(recentSearches.prefix(20))
        d.set(recentSearches, forKey: "recentSearches")
    }
    func savePlaylists() { save(playlists, "playlists") }
}

final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSString, UIImage>()
    init() { cache.countLimit = 120; cache.totalCostLimit = 32 << 20 }
    func image(_ url: URL, completion: @escaping (UIImage?) -> Void) {
        if let hit = cache.object(forKey: url.absoluteString as NSString) { completion(hit); return }
        API.session.dataTask(with: url) { [weak self] data, _, _ in
            let img = data.flatMap(UIImage.init(data:))
            if let img = img { self?.cache.setObject(img, forKey: url.absoluteString as NSString) }
            DispatchQueue.main.async { completion(img) }
        }.resume()
    }
}
