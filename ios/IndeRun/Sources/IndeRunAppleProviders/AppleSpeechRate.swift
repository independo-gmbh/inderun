import AVFoundation

/// Converts the shared relative speaking rate (ADR 025: 1 is the voice's normal pace, 2 twice as
/// fast, 0.6 at 60 % of it) to `AVSpeechUtterance.rate`.
///
/// `AVSpeechUtterance.rate` is a 0 to 1 scale whose default 0.5 is the voice's normal pace, but its
/// speed is neither linear nor symmetric around the default: for the default voices 0 is about
/// 0.56 times the normal speed and 1 about 4 times it, so scaling the default linearly made 2
/// about 4 times as fast and 0.5 about 0.77 times. This mapping is the inverse of the measured
/// curve, by linear interpolation between measured points, so a requested rate means that many
/// times the normal speed as it does on Android and the Web.
///
/// How the points were measured (2026-12-15): `AVSpeechSynthesizer.write` rendered a two-sentence
/// German and English text (about 10 to 12 seconds at the default rate) while
/// `AVSpeechUtterance.rate` was swept from `AVSpeechUtteranceMinimumSpeechRate` to
/// `AVSpeechUtteranceMaximumSpeechRate` in steps of 0.02 (0.005 below 0.8 on the simulator). The
/// speed at a rate is the duration of speech at the default rate divided by the duration at that
/// rate, both without leading and trailing silence. Runs on macOS 27.2.1 (26B131) and the iOS 27.0
/// simulator (24A434), Xcode 27.3, gave the same curve on both:
///
/// - `standardPoints`: the compact and super-compact voices (Anna `de-DE`, Samantha `en-US`, Daniel
///   `en-GB`), identical within 0.5 % for all three. Their speed moves in steps (below the default
///   only 1/1.1, 1/1.2 … 1/1.8 of the normal speed are produced), so each point is the middle of
///   the rate interval that gives one step, and a requested speed between two steps lands on one
///   of them, within about 5 % from 0.6 to 2. The slowest speed is 0.556 at rate 0, so 0.5 is not
///   reachable, which is why the declared rate range starts at 0.6.
/// - `eloquencePoints`: the Eloquence voices (`com.apple.eloquence.*`; Reed and Sandy `de-DE`, Flo
///   `en-US`), which follow a different, almost continuous curve (0.415 at rate 0, 11 at rate 1);
///   the standard points would make 0.6 about 0.43 for them.
///
/// Not measured, and mapped with `standardPoints`: enhanced and premium voices (none were installed)
/// and the MacinTalk voices (`com.apple.speech.synthesis.voice.*`, novelty voices included). Fred
/// treats exactly 0.5 as its own default and follows a third curve elsewhere; with these points it
/// runs about 10 to 20 % faster than requested. A future OS can change any curve; re-measure then.
///
/// 1 maps to exactly `AVSpeechUtteranceDefaultSpeechRate`. The result is clamped to the platform's
/// minimum and maximum rate; the declared range keeps requests well inside both.
enum AppleSpeechRate {
    /// `(relative speed, AVSpeechUtterance.rate)`, both strictly increasing.
    static let standardPoints: [(speed: Double, rate: Float)] = [
        (0.556, 0), (0.589, 0.035), (0.625, 0.075), (0.667, 0.1225), (0.715, 0.18), (0.770, 0.2475),
        (0.833, 0.3175), (0.909, 0.4025), (1, 0.5), (1.038, 0.5075), (1.078, 0.5175), (1.122, 0.525),
        (1.182, 0.5325), (1.235, 0.54), (1.293, 0.55), (1.357, 0.5625), (1.427, 0.575), (1.505, 0.59),
        (1.592, 0.605), (1.715, 0.6225), (1.829, 0.645), (1.959, 0.665), (2.109, 0.6875), (2.284, 0.72),
        (2.489, 0.76), (2.806, 0.8125), (3.125, 0.87), (3.521, 0.93), (4.04, 1)
    ]

    /// `(relative speed, AVSpeechUtterance.rate)` for `com.apple.eloquence.*`, both strictly increasing.
    static let eloquencePoints: [(speed: Double, rate: Float)] = [
        (0.415, 0), (0.449, 0.06), (0.488, 0.1), (0.526, 0.14), (0.571, 0.2), (0.618, 0.24), (0.672, 0.28),
        (0.725, 0.32), (0.788, 0.38), (0.855, 0.42), (0.927, 0.46), (1, 0.5), (1.089, 0.52), (1.191, 0.54),
        (1.316, 0.56), (1.494, 0.58), (1.616, 0.6), (1.795, 0.62), (1.959, 0.64), (2.125, 0.66), (2.432, 0.68),
        (2.936, 0.72), (3.811, 0.78), (5.152, 0.84), (6.801, 0.9), (11.098, 1)
    ]

    /// The measured points for the voice with this identifier.
    static func points(voiceIdentifier: String) -> [(speed: Double, rate: Float)] {
        voiceIdentifier.hasPrefix("com.apple.eloquence.") ? eloquencePoints : standardPoints
    }

    /// The `AVSpeechUtterance.rate` that speaks `relativeSpeed` times the voice's normal speed.
    static func utteranceRate(relativeSpeed: Double, voiceIdentifier: String) -> Float {
        guard relativeSpeed.isFinite, relativeSpeed != 1 else { return AVSpeechUtteranceDefaultSpeechRate }
        let points = points(voiceIdentifier: voiceIdentifier)
        guard let upper = points.firstIndex(where: { $0.speed >= relativeSpeed }) else {
            return AVSpeechUtteranceMaximumSpeechRate
        }
        guard upper > 0 else { return AVSpeechUtteranceMinimumSpeechRate }
        let low = points[upper - 1]
        let high = points[upper]
        let fraction = (relativeSpeed - low.speed) / (high.speed - low.speed)
        let rate = low.rate + Float(fraction) * (high.rate - low.rate)
        return min(max(rate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
    }
}
