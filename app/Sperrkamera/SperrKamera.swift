import AVKit
import ExtensionKit
import LockedCameraCapture
import SwiftUI

/// Sperrbildschirm-Kamera (Locked Camera Capture). Startet über die Kamerataste, das Control oder die
/// Aktionstaste, wenn das iPhone gesperrt ist.
///
/// Ablauf (dritter Nachtrag A5): Der Sucher erscheint sofort (Apple verlangt das), gleich danach fordert
/// die Erweiterung **einmal** von selbst `openApplication(for:)` an → iOS fragt Face ID/Code → die volle App öffnet
/// die Schnellkamera mit allen Optionen. Bricht der Nutzer ab oder schlägt es fehl, bleibt ein einfacher Sucher als Notlösung:
/// Foto geht wie bisher (`<ms>_<id>.jpg` in `sessionContentURL`, Übernahme nach dem Entsperren) und genau ein Knopf
/// „Entsperren für alle Optionen“. Kein automatischer Neuversuch.
@main
struct ScottySperrkamera: LockedCameraCaptureExtension {
    var body: some LockedCameraCaptureExtensionScene {
        LockedCameraCaptureUIScene { session in
            SperrKameraAnsicht(session: session)
        }
    }
}

private enum Farben {
    static let karte = Color(white: 0.11)
    static let knopf = Color(white: 0.2)
}

struct SperrKameraAnsicht: View {
    let session: LockedCameraCaptureSession

    @State private var sitzung = KameraSitzung()
    @State private var erlaubnis = KameraErlaubnis.aktuell
    @State private var fotos = 0
    @State private var ausloeserZaehler = 0
    @State private var abdunkeln = false
    @State private var meldung: String?
    @State private var oeffnet = false
    /// Höchstens ein automatischer Versuch je Start der Erweiterung.
    @State private var automatischVersucht = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if erlaubnis == .erlaubt {
                SucherVorschau(sitzung: sitzung)
                    .ignoresSafeArea()
                Color.black
                    .opacity(abdunkeln ? 0.55 : 0)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            VStack(spacing: 8) {
                if let meldung {
                    Text(meldung)
                        .font(.subheadline.weight(.medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Farben.karte))
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .transition(.opacity)
                }
                Spacer()
                if erlaubnis != .erlaubt {
                    Text("Die Kamera ist für Scotty noch nicht erlaubt. Entsperre, dann fragt Scotty danach.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Spacer()
                }
                leiste
            }
            .foregroundStyle(.white)
        }
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .sensoryFeedback(.impact(weight: .medium), trigger: ausloeserZaehler)
        .onCameraCaptureEvent(isEnabled: erlaubnis == .erlaubt) { ereignis in
            if ereignis.phase == .began { ausloesen() }
        }
        .onAppear {
            if erlaubnis == .erlaubt { sitzung.starten() }
        }
        .task {
            // Sucher zuerst zeigen, dann einmal von selbst entsperren lassen.
            guard !automatischVersucht else { return }
            automatischVersucht = true
            try? await Task.sleep(for: .milliseconds(300))
            await oeffneApp()
        }
        .onChange(of: phase) { _, neu in
            if neu == .active, erlaubnis == .erlaubt { sitzung.starten() }
            if neu == .background { sitzung.anhalten() }
        }
        .animation(.snappy, value: meldung)
    }

    // MARK: Unten: Entsperren · Auslöser · Zähler

    private var leiste: some View {
        HStack(alignment: .center) {
            Button {
                Task { await oeffneApp() }
            } label: {
                VStack(spacing: 6) {
                    Image(systemName: oeffnet ? "lock.open" : "lock")
                        .font(.title3.weight(.semibold))
                        .frame(width: 52, height: 52)
                        .background(Circle().fill(Farben.knopf))
                    Text("Entsperren für alle Optionen")
                        .font(.caption.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                .frame(width: 104)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(oeffnet)
            Spacer(minLength: 0)
            Button(action: ausloesen) {
                ZStack {
                    Circle().strokeBorder(Color.white, lineWidth: 5).frame(width: 84, height: 84)
                    Circle().fill(Color.white).frame(width: 68, height: 68)
                }
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(erlaubnis != .erlaubt)
            .opacity(erlaubnis == .erlaubt ? 1 : 0.35)
            .accessibilityLabel("Foto aufnehmen")
            .offset(y: -11)
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                Text(fotos == 0 ? " " : "\(fotos)")
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                Text(fotos == 1 ? "Foto" : fotos == 0 ? " " : "Fotos")
                    .font(.caption.weight(.semibold))
            }
            .frame(width: 104)
            .accessibilityElement(children: .combine)
            .accessibilityHidden(fotos == 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 4)
        .background(Color.black.ignoresSafeArea(edges: .bottom))
    }

    // MARK: Abläufe

    private func ausloesen() {
        guard erlaubnis == .erlaubt else { return }
        ausloeserZaehler += 1
        withAnimation(.easeOut(duration: 0.06)) { abdunkeln = true }
        Task {
            try? await Task.sleep(for: .milliseconds(110))
            withAnimation(.easeIn(duration: 0.2)) { abdunkeln = false }
        }
        let foto = Sperrfoto(zeitpunkt: Date())
        let ziel = session.sessionContentURL.appendingPathComponent(foto.dateiname)
        Task {
            do {
                let daten = try await sitzung.foto()
                try await Task.detached(priority: .userInitiated) {
                    try FileManager.default.createDirectory(at: ziel.deletingLastPathComponent(),
                                                            withIntermediateDirectories: true)
                    // Dateischutz „bis zur ersten Entsperrung“: bei gesperrtem Gerät anlegbar.
                    try daten.write(to: ziel, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                }.value
                fotos += 1
                melde("Gespeichert. Das Foto erscheint in Scotty, sobald du entsperrst.")
            } catch {
                melde("Foto nicht gespeichert: \(error.localizedDescription)")
            }
        }
    }

    /// Entsperren (Face ID/Code) und Scotty in der Schnellkamera öffnen. Bei Abbruch bleibt der Sucher.
    private func oeffneApp() async {
        guard !oeffnet else { return }
        oeffnet = true
        defer { oeffnet = false }
        do {
            let aktivitaet = NSUserActivity(activityType: NSUserActivityTypeLockedCameraCapture)
            aktivitaet.title = "Scotty-Kamera"
            aktivitaet.userInfo = SperrAktion.kamera.userInfo
            try await session.openApplication(for: aktivitaet)
        } catch let fehler as LockedCameraCaptureSession.ApplicationLaunchError {
            melde(fehler == .authenticationFailed
                  ? "Nicht entsperrt. Fotos gehen trotzdem, sie erscheinen nach dem Entsperren in Scotty."
                  : (fehler.failureReason ?? "Scotty konnte nicht geöffnet werden."))
        } catch {
            melde("Scotty konnte nicht geöffnet werden: \(error.localizedDescription)")
        }
    }

    private func melde(_ text: String) {
        meldung = text
        Task {
            try? await Task.sleep(for: .seconds(5))
            if meldung == text { meldung = nil }
        }
    }
}
