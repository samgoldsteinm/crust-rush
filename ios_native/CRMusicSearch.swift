// Crust Rush on the iPhone: the game's Apple Music search, through Apple's own catalogue search (MusicKit), the same
// search the Music app uses: it fixes spelling, knows the listener's country, and ranks songs the way the Music app does.
// Needs MusicKit switched on for the app's ID (developer.apple.com > Identifiers > com.samgoldsteinm.crustrush >
// App Services > MusicKit). Until then the search fails and the game falls back to Apple's public song search.
// Called from CRMusic.m ("search <words>"); the answer goes back as JSON in CR_MUSIC_SEARCH.

import Foundation
import MusicKit

@objc(CRMusicSearch) public class CRMusicSearch: NSObject {
    @objc public static func search(_ term: String, done: @escaping (String) -> Void) {
        Task {
            var answer: [String: Any] = ["q": term, "ok": false]
            do {
                if MusicAuthorization.currentStatus == .notDetermined {
                    _ = await MusicAuthorization.request()
                }
                var req = MusicCatalogSearchRequest(term: term, types: [Song.self])
                req.limit = 25
                let res = try await req.response()
                var rows: [[String: String]] = []
                for s in res.songs {
                    rows.append(["id": s.id.rawValue, "title": s.title, "artist": s.artistName,
                                 "art": s.artwork?.url(width: 100, height: 100)?.absoluteString ?? ""])
                }
                answer["ok"] = true
                answer["results"] = rows
            } catch {
                answer["err"] = String(describing: error)
            }
            let data = (try? JSONSerialization.data(withJSONObject: answer)) ?? Data()
            let out = String(data: data, encoding: .utf8) ?? "{}"
            await MainActor.run { done(out) }
        }
    }
}
