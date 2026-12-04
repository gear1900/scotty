import Foundation

/// Was in Version 1 ausgeblendet ist. Der Code bleibt; einschalten heißt hier `true` setzen. Nur an dieser Stelle.
public enum Funktionen {
    /// Wecker (AlarmKit, Seite „Wecker“ unter Körper): in Version 1 drin (Entscheid 28.11., am iPhone benutzt).
    /// Braucht `NSAlarmKitUsageDescription` in `Scotty/Info.plist`.
    public static let wecker = true
    /// Rohpakete der Waage (Waage › Technik): nur zum Entschlüsseln des Protokolls gebaut.
    public static let waagenRohdaten = false
}
