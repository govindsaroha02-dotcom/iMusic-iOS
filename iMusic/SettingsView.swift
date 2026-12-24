import SwiftUI
import AuthenticationServices
import CryptoKit

struct SettingsView: View {
    @AppStorage("appearance") var appearance = AppearanceMode.system.rawValue
    @AppStorage("jamendoId") var jamendoId = ""
    @AppStorage("ytKey") var ytKey = ""
    @AppStorage("ytToken") var ytToken = ""
    @State private var message: String?
    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppearanceMode.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) }
                }.pickerStyle(.segmented)
            }
            Section("YouTube") {
                if ytToken.isEmpty {
                    Button("Sign in with Google") { GoogleSignIn.shared.start { token, err in
                        if let token = token { ytToken = token; message = "YouTube Connected ✓" }
                        else { message = err ?? "Sign-in could not be completed." }
                    } }.foregroundColor(accentBlue)
                } else {
                    Text("YouTube: Connected (Google sign-in)")
                    Button("Sign Out") { ytToken = "" }
                }
                SecureField("YouTube API Key (optional)", text: $ytKey)
                Text("Sign in, or paste your own free YouTube Data API key. It stays on this iPhone only.")
                    .font(.footnote).foregroundColor(.secondary)
            }
            Section("Jamendo") {
                TextField("Jamendo Client ID (optional, free)", text: $jamendoId)
                    .autocapitalization(.none)
                Text("Free Client ID from developer.jamendo.com. It stays on this iPhone only.")
                    .font(.footnote).foregroundColor(.secondary)
            }
            Section("Connect") {
                Text("Open the official app or website to sign in there. iMusic never asks for your Apple, Spotify or YouTube Music password, and their songs stay in their own apps.")
                    .font(.footnote).foregroundColor(.secondary)
                connectRow("Apple Music", "music.note",
                           app: "music://", web: "https://music.apple.com",
                           search: "https://music.apple.com/search?term=")
                connectRow("Spotify", "waveform",
                           app: "spotify://", web: "https://open.spotify.com",
                           search: "spotify:search:")
                connectRow("YouTube Music", "play.circle",
                           app: "youtubemusic://", web: "https://music.youtube.com",
                           search: "https://music.youtube.com/search?q=")
            }
            Section("About") {
                Text("Songs: Internet Archive, Audius, Wavlake, Jamendo, Radio Browser and YouTube (official player). Lyrics: LRCLIB.")
                    .font(.footnote).foregroundColor(.secondary)
            }
            if let message = message { Section { Text(message) } }
        }
        .navigationTitle("Settings")
    }
    func connectRow(_ name: String, _ icon: String, app: String, web: String, search: String) -> some View {
        Menu {
            Button("Open (sign in there)") { open(app, fallback: web) }
            Button("Search current song") {
                let q = Player.shared.current.map { $0.title + " " + $0.artist } ?? ""
                open(search + (q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""), fallback: web)
            }
            Button("Share my playlist as text") {
                let text = Store.shared.favourites.map { $0.title + " - " + $0.artist }.joined(separator: "\n")
                let vc = UIActivityViewController(activityItems: [text], applicationActivities: nil)
                UIApplication.shared.windows.first?.rootViewController?.present(vc, animated: true)
            }
        } label: {
            HStack { Image(systemName: icon).foregroundColor(accentBlue); Text(name).foregroundColor(.primary) }
        }
    }
    func open(_ s: String, fallback: String) {
        guard let url = URL(string: s) else { return }
        UIApplication.shared.open(url, options: [:]) { ok in
            if !ok, let f = URL(string: fallback) { UIApplication.shared.open(f) }
        }
    }
}

// OAuth 2.0 authorization code + PKCE, scope youtube.readonly.
// Client ID is the iOS-type client already created for iMusic (not a secret).
final class GoogleSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = GoogleSignIn()
    static let clientId = "712921515539-8udub21etcae1n84uk1vuhire9mncek4.apps.googleusercontent.com"
    static var redirectScheme: String {
        "com.googleusercontent.apps." + clientId.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
    }
    private var session: ASWebAuthenticationSession?
    private var verifier = ""

    func start(completion: @escaping (String?, String?) -> Void) {
        verifier = Self.random(64)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8)))
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [
            URLQueryItem(name: "client_id", value: Self.clientId),
            URLQueryItem(name: "redirect_uri", value: Self.redirectScheme + ":/oauth2redirect"),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "https://www.googleapis.com/auth/youtube.readonly"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]
        session = ASWebAuthenticationSession(url: c.url!, callbackURLScheme: Self.redirectScheme) { [weak self] url, _ in
            guard let self = self, let url = url,
                  let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "code" })?.value else {
                DispatchQueue.main.async { completion(nil, "Sign-in was cancelled.") }
                return
            }
            self.exchange(code: code, completion: completion)
        }
        session?.presentationContextProvider = self
        session?.prefersEphemeralWebBrowserSession = false
        session?.start()
    }
    private func exchange(code: String, completion: @escaping (String?, String?) -> Void) {
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = ["code": code, "client_id": Self.clientId, "code_verifier": verifier,
                    "redirect_uri": Self.redirectScheme + ":/oauth2redirect",
                    "grant_type": "authorization_code"]
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }
            .joined(separator: "&")
        req.httpBody = Data(body.utf8)
        API.session.dataTask(with: req) { data, _, _ in
            let root = API.json(data) as? [String: Any]
            DispatchQueue.main.async {
                if let token = root?["access_token"] as? String { completion(token, nil) }
                else { completion(nil, "Google sign-in could not be verified. Please try again.") }
            }
        }.resume()
    }
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.windows.first ?? ASPresentationAnchor()
    }
    static func random(_ n: Int) -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<n).map { _ in chars.randomElement()! })
    }
}
