import Foundation

// Legal sources only. No YouTube extraction / hidden playback.
enum API {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 8
        c.timeoutIntervalForResource = 15
        c.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 64 << 20, diskPath: "imusic")
        c.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: c)
    }()
    private static var cache: [String: ([Track], Date)] = [:]
    private static let lock = NSLock()

    static func get(_ url: String, headers: [String: String] = [:], completion: @escaping (Data?) -> Void) {
        guard let u = URL(string: url) else { completion(nil); return }
        var r = URLRequest(url: u)
        headers.forEach { r.setValue($0.value, forHTTPHeaderField: $0.key) }
        session.dataTask(with: r) { d, resp, _ in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            completion(code == 200 ? d : nil)
        }.resume()
    }
    static func json(_ d: Data?) -> Any? {
        guard let d = d else { return nil }
        return try? JSONSerialization.jsonObject(with: d)
    }
    static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }

    static func searchAll(_ query: String, jamendoId: String, ytKey: String, ytToken: String,
                          completion: @escaping ([Track], String?) -> Void) {
        let key = query.lowercased()
        lock.lock()
        if let hit = cache[key], Date().timeIntervalSince(hit.1) < 600 {
            lock.unlock(); completion(hit.0, nil); return
        }
        lock.unlock()
        let group = DispatchGroup()
        var audio: [Track] = [], yt: [Track] = [], ytError: String?
        let q = DispatchQueue(label: "merge")
        func add(_ tracks: [Track], youtube: Bool = false) {
            q.sync { if youtube { yt += tracks } else { audio += tracks } }
        }
        group.enter(); searchIA(query) { add($0); group.leave() }
        group.enter(); searchAudius(query) { add($0); group.leave() }
        group.enter(); searchWavlake(query) { add($0); group.leave() }
        if !jamendoId.isEmpty { group.enter(); searchJamendo(query, id: jamendoId) { add($0); group.leave() } }
        if query.lowercased().contains("radio") { group.enter(); searchRadio(query) { add($0); group.leave() } }
        if !ytToken.isEmpty || !ytKey.isEmpty {
            group.enter()
            searchYouTube(query, key: ytKey, token: ytToken) { tracks, err in
                add(tracks, youtube: true); q.sync { ytError = err }; group.leave()
            }
        }
        group.notify(queue: .main) {
            // Exact title first, audio before YouTube, dedupe by title+artist.
            let words = key.split(separator: " ").map(String.init).filter { !["song","songs","by","feat","ft"].contains($0) }
            func score(_ t: Track) -> Int {
                let title = t.title.lowercased(), artist = t.artist.lowercased()
                var s = t.isYouTube ? 0 : 20
                if words.allSatisfy({ title.contains($0) || artist.contains($0) }) { s += 50 }
                if title == words.joined(separator: " ") { s += 40 }
                if title.contains("cover") || title.contains("karaoke") || title.contains("remix") { s -= 25 }
                return s
            }
            var seen = Set<String>(), out: [Track] = []
            for t in (audio + yt).sorted(by: { score($0) > score($1) }) {
                let k = (t.title.lowercased() + "|" + t.artist.lowercased())
                    .filter { $0.isLetter || $0.isNumber }
                if seen.insert(k).inserted { out.append(t) }
            }
            lock.lock(); cache[key] = (out, Date()); lock.unlock()
            completion(out, ytError)
        }
    }

    static func searchIA(_ query: String, completion: @escaping ([Track]) -> Void) {
        let url = "https://archive.org/advancedsearch.php?q=\(enc("(\(query)) AND mediatype:audio AND -access-restricted-item:true"))&fl[]=identifier&fl[]=title&fl[]=creator&rows=12&output=json"
        get(url) { d in
            guard let root = json(d) as? [String: Any],
                  let docs = (root["response"] as? [String: Any])?["docs"] as? [[String: Any]] else { completion([]); return }
            let group = DispatchGroup(); var out: [Track] = []; let q = DispatchQueue(label: "ia")
            for doc in docs.prefix(8) {
                guard let id = doc["identifier"] as? String else { continue }
                group.enter()
                get("https://archive.org/metadata/\(id)") { md in
                    defer { group.leave() }
                    guard let m = json(md) as? [String: Any],
                          let files = m["files"] as? [[String: Any]] else { return }
                    let audio = files.filter {
                        let n = ($0["name"] as? String ?? "").lowercased()
                        return n.hasSuffix(".mp3") || n.hasSuffix(".m4a") || n.hasSuffix(".ogg")
                    }.sorted { (($0["size"] as? String).flatMap(Int.init) ?? 0) > (($1["size"] as? String).flatMap(Int.init) ?? 0) }
                    guard let f = audio.first, let name = f["name"] as? String else { return }
                    let meta = m["metadata"] as? [String: Any]
                    let title = (meta?["title"] as? String) ?? (doc["title"] as? String) ?? id
                    let artist = (meta?["creator"] as? String) ?? (doc["creator"] as? String) ?? "Unknown Artist"
                    let dur = Double(f["length"] as? String ?? "") ?? 0
                    q.sync { out.append(Track(sourceId: id, title: title, artist: artist,
                        artwork: "https://archive.org/services/img/\(id)",
                        streamURL: "https://archive.org/download/\(id)/\(enc(name))",
                        duration: dur, source: "Internet Archive")) }
                }
            }
            group.notify(queue: .main) { completion(out) }
        }
    }

    static func searchAudius(_ query: String, completion: @escaping ([Track]) -> Void) {
        get("https://api.audius.co/v1/tracks/search?query=\(enc(query))&app_name=iMusic") { d in
            guard let root = json(d) as? [String: Any], let data = root["data"] as? [[String: Any]] else { completion([]); return }
            completion(data.prefix(15).compactMap { t in
                guard let id = t["id"] as? String, let title = t["title"] as? String else { return nil }
                let user = t["user"] as? [String: Any]
                let art = (t["artwork"] as? [String: Any])?["480x480"] as? String
                return Track(sourceId: id, title: title, artist: user?["name"] as? String ?? "Unknown Artist",
                    artwork: art, streamURL: "https://api.audius.co/v1/tracks/\(id)/stream?app_name=iMusic",
                    duration: t["duration"] as? Double ?? 0, source: "Audius")
            })
        }
    }

    static func searchWavlake(_ query: String, completion: @escaping ([Track]) -> Void) {
        get("https://wavlake.com/api/v1/content/search?term=\(enc(query))") { d in
            guard let root = json(d) as? [String: Any], let data = root["data"] as? [[String: Any]] else { completion([]); return }
            completion(data.compactMap { t in
                guard (t["type"] as? String) == "track", let id = t["id"] as? String,
                      let title = t["title"] as? String, let media = t["mediaUrl"] as? String else { return nil }
                return Track(sourceId: id, title: title, artist: t["artist"] as? String ?? "Unknown Artist",
                    artwork: t["artworkUrl"] as? String, streamURL: media,
                    duration: t["duration"] as? Double ?? 0, source: "Wavlake")
            })
        }
    }

    static func searchJamendo(_ query: String, id: String, completion: @escaping ([Track]) -> Void) {
        get("https://api.jamendo.com/v3.0/tracks/?client_id=\(enc(id))&format=json&limit=15&search=\(enc(query))&audioformat=mp32") { d in
            guard let root = json(d) as? [String: Any], let data = root["results"] as? [[String: Any]] else { completion([]); return }
            completion(data.compactMap { t in
                guard let tid = t["id"] as? String, let title = t["name"] as? String,
                      let audio = t["audio"] as? String, !audio.isEmpty else { return nil }
                return Track(sourceId: tid, title: title, artist: t["artist_name"] as? String ?? "Unknown Artist",
                    artwork: t["image"] as? String, streamURL: audio,
                    duration: t["duration"] as? Double ?? 0, source: "Jamendo")
            })
        }
    }

    static func searchRadio(_ query: String, completion: @escaping ([Track]) -> Void) {
        let term = query.lowercased().replacingOccurrences(of: "radio", with: "").trimmingCharacters(in: .whitespaces)
        get("https://de1.api.radio-browser.info/json/stations/search?name=\(enc(term.isEmpty ? "punjabi" : term))&limit=15&hidebroken=true") { d in
            guard let data = json(d) as? [[String: Any]] else { completion([]); return }
            completion(data.compactMap { s in
                guard let url = s["url_resolved"] as? String, !url.contains(".m3u8"),
                      let name = s["name"] as? String else { return nil }
                return Track(sourceId: s["stationuuid"] as? String ?? url, title: name,
                    artist: s["country"] as? String ?? "Live Radio", artwork: s["favicon"] as? String,
                    streamURL: url, source: "Radio")
            })
        }
    }

    static func searchYouTube(_ query: String, key: String, token: String,
                              completion: @escaping ([Track], String?) -> Void) {
        var url = "https://www.googleapis.com/youtube/v3/search?part=snippet&type=video&videoEmbeddable=true&maxResults=20&q=\(enc(query))"
        var headers: [String: String] = [:]
        if !token.isEmpty { headers["Authorization"] = "Bearer \(token)" }
        else { url += "&key=\(enc(key))" }
        get(url, headers: headers) { d in
            guard let root = json(d) as? [String: Any] else { completion([], "YouTube could not be reached."); return }
            if let err = root["error"] as? [String: Any] {
                let msg = (err["message"] as? String ?? "").lowercased()
                completion([], msg.contains("quota") ? "YouTube quota full for today. It resets at midnight Pacific Time; audio songs still work."
                                                     : "YouTube sign-in/key needs attention in Settings.")
                return
            }
            let items = root["items"] as? [[String: Any]] ?? []
            completion(items.compactMap { item in
                guard let vid = (item["id"] as? [String: Any])?["videoId"] as? String,
                      let sn = item["snippet"] as? [String: Any] else { return nil }
                let thumbs = sn["thumbnails"] as? [String: Any]
                let art = ((thumbs?["high"] as? [String: Any])?["url"] as? String)
                return Track(sourceId: vid, title: sn["title"] as? String ?? "YouTube",
                    artist: sn["channelTitle"] as? String ?? "YouTube", artwork: art,
                    youtubeId: vid, source: "YouTube")
            }, nil)
        }
    }

    static func lyrics(title: String, artist: String, completion: @escaping (String?) -> Void) {
        get("https://lrclib.net/api/get?track_name=\(enc(title))&artist_name=\(enc(artist))") { d in
            let root = json(d) as? [String: Any]
            completion((root?["syncedLyrics"] as? String) ?? (root?["plainLyrics"] as? String))
        }
    }

    // Related: same artist > same language script > title similarity. No unrelated mix.
    static func related(seed: Track, pool: [Track]) -> [Track] {
        func indic(_ s: String) -> Bool { s.unicodeScalars.contains { (0x0900...0x0A7F).contains($0.value) } }
        let seedIndic = indic(seed.title + seed.artist)
        return pool.filter { $0.id != seed.id }.sorted { a, b in
            func s(_ t: Track) -> Int {
                var v = 0
                if t.artist.lowercased() == seed.artist.lowercased() { v += 100 }
                if seedIndic && indic(t.title + t.artist) { v += 40 }
                if seedIndic && !indic(t.title + t.artist) && t.artist.lowercased() != seed.artist.lowercased() { v -= 60 }
                v += Set(seed.title.lowercased().split(separator: " ")).intersection(Set(t.title.lowercased().split(separator: " "))).count * 5
                if !t.isYouTube { v += 10 }
                return v
            }
            return s(a) > s(b)
        }
    }
}
