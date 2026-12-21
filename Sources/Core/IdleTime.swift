import Foundation

/// The auto-lock wait, kept in seconds and shown as seconds or minutes.
enum IdleTime {
    enum Unit: String, CaseIterable {
        case seconds
        case minutes

        var seconds: Int { self == .minutes ? 60 : 1 }
    }

    /// A typed amount in the chosen unit, as seconds in the allowed range. The amount is
    /// capped before multiplying, so a huge number can't overflow.
    static func seconds(amount: Int, unit: Unit) -> Int {
        let largest = Config.idleSecondsRange.upperBound / unit.seconds
        return clamp(min(max(amount, 0), largest) * unit.seconds)
    }

    static func clamp(_ seconds: Int) -> Int {
        min(max(seconds, Config.idleSecondsRange.lowerBound), Config.idleSecondsRange.upperBound)
    }

    /// Minutes when it is a whole number of minutes, otherwise seconds.
    static func naturalUnit(for seconds: Int) -> Unit {
        seconds >= 60 && seconds % 60 == 0 ? .minutes : .seconds
    }

    /// "45 s", "2 min", "1 min 30 s".
    static func describe(_ seconds: Int) -> String {
        let minutes = seconds / 60
        let rest = seconds % 60
        if minutes == 0 { return "\(rest) s" }
        return rest == 0 ? "\(minutes) min" : "\(minutes) min \(rest) s"
    }
}
