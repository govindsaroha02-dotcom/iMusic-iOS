import Foundation

struct Track: Identifiable, Codable, Hashable {
    var id: String { source + ":" + sourceId }
    var sourceId: String
    var title: String
    var artist: String
    var artwork: String?
    var streamURL: String?      // audio sources only
    var youtubeId: String?      // YouTube only, official embed
    var duration: Double = 0
    var source: String          // Internet Archive / Audius / Wavlake / Jamendo / Radio / YouTube
    var isYouTube: Bool { youtubeId != nil }
    var isRadio: Bool { source == "Radio" }
}

struct Playlist: Identifiable, Codable {
    var id = UUID().uuidString
    var name: String
    var tracks: [Track] = []
}

enum AppearanceMode: String, CaseIterable { case system = "System", dark = "Dark", light = "Light" }
