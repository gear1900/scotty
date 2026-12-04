import AVFoundation
import SwiftUI

// Animation zur Ausführung einer Übung (Vertrag 1.22): eigene, selbst gezeichnete Schleifen, als stumme Videos in
// der App mitgeliefert (`Ressourcen/Uebungsfilme/<film>.mp4` für dunkel, `<film>-hell.mp4` für hell).
// Gibt es zu einer Übung noch keinen Film, steht dort ein Platzhalter.

enum UebungsFilme {
    /// Seitenverhältnis der Filme (800 × 680).
    static let seiten: CGFloat = 800.0 / 680.0

    /// Datei zum Film in der passenden Helligkeit; `nil`, wenn die App diesen Film (noch) nicht mitbringt.
    static func datei(_ film: String?, hell: Bool, bundle: Bundle = .main) -> URL? {
        guard let film = film?.trimmingCharacters(in: .whitespaces).lowercased(), !film.isEmpty,
              film.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        return bundle.url(forResource: hell ? "\(film)-hell" : film, withExtension: "mp4")
            ?? bundle.url(forResource: film, withExtension: "mp4")
    }
}

/// Film in Endlosschleife, ohne Ton und ohne Bedienleiste. Antippen hält an und setzt fort.
struct UebungsFilm: View {
    let url: URL
    let name: String
    @Environment(\.accessibilityReduceMotion) private var wenigerBewegung
    @State private var laeuft = true

    var body: some View {
        FilmFlaeche(url: url, laeuft: laeuft)
            .aspectRatio(UebungsFilme.seiten, contentMode: .fit)
            .overlay(alignment: .bottomTrailing) {
                if !laeuft {
                    Image(systemName: "play.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(.black.opacity(0.45), in: Circle())
                        .padding(10)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { laeuft.toggle() }
            .onAppear { laeuft = !wenigerBewegung }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Animation zur Ausführung: \(name)")
            .accessibilityValue(laeuft ? "läuft" : "angehalten")
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Hält die Animation an oder setzt sie fort")
    }
}

/// Platzhalter, solange es zu einer Übung noch keine Animation gibt.
struct UebungsFilmPlatzhalter: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "figure.strengthtraining.traditional")
                .font(.title2)
                .foregroundStyle(.tertiary)
                .frame(width: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Animation folgt")
                Text("Für diese Übung gibt es noch keine Animation.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct FilmFlaeche: UIViewRepresentable {
    let url: URL
    let laeuft: Bool

    func makeUIView(context: Context) -> FilmAnsicht { FilmAnsicht() }

    func updateUIView(_ ansicht: FilmAnsicht, context: Context) {
        ansicht.zeige(url)
        ansicht.setze(laeuft: laeuft)
    }

    static func dismantleUIView(_ ansicht: FilmAnsicht, coordinator: ()) { ansicht.stoppe() }
}

final class FilmAnsicht: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    private var spieler: AVQueuePlayer?
    private var schleife: AVPlayerLooper?
    private var url: URL?
    private var soll = false

    func zeige(_ neu: URL) {
        guard neu != url else { return }
        url = neu
        let s = AVQueuePlayer()
        // Stumm und ohne eigene Tonsitzung: Musik und Podcasts laufen weiter.
        s.isMuted = true
        s.allowsExternalPlayback = false
        s.preventsDisplaySleepDuringVideoPlayback = false
        s.audiovisualBackgroundPlaybackPolicy = .pauses
        schleife = AVPlayerLooper(player: s, templateItem: AVPlayerItem(url: neu))
        spieler = s
        (layer as? AVPlayerLayer)?.player = s
        (layer as? AVPlayerLayer)?.videoGravity = .resizeAspect
        if soll { s.play() }
    }

    func setze(laeuft: Bool) {
        soll = laeuft
        if laeuft { spieler?.play() } else { spieler?.pause() }
    }

    func stoppe() {
        spieler?.pause()
        schleife?.disableLooping()
        (layer as? AVPlayerLayer)?.player = nil
        spieler = nil; schleife = nil; url = nil
    }
}
