import Foundation

extension GeraetPosten {
    /// „Pommes (150 g)“ – wie die Zeilen im Tagesstand.
    public var zeilenTitel: String {
        guard let m = menge, m > 0 else { return name }
        return "\(name) (\(Int(m.rounded())) \(einheit))"
    }
}
