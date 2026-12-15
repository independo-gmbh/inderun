import AVFoundation

/// Converts the shared relative speaking rate (ADR 025: 1 is the voice's normal pace, 2 twice as
/// fast, 0.6 at 60 % of it) to `AVSpeechUtterance.rate`.
///
/// `AVSpeechUtterance.rate` is a 0 to 1 scale whose default 0.5 is the voice's normal pace, but its
/// speed is neither linear nor symmetric around the default: for the default voices 1 is about 4
/// times the normal speed and 0 about half of it, so scaling the default linearly made 2 about 4
/// times as fast and 0.5 about 0.77 times. This mapping is the inverse of the measured curve, by
/// linear interpolation between measured points, so a requested rate means that many times the
/// normal speed, as it does on Android and the Web.
///
/// How the points were measured (2026-12-15): `AVSpeechSynthesizer.write` rendered a two-sentence
/// German and English text (about 10 to 12 seconds at the default rate) while
/// `AVSpeechUtterance.rate` was swept from `AVSpeechUtteranceMinimumSpeechRate` to
/// `AVSpeechUtteranceMaximumSpeechRate` in steps of 0.02 (0.005 below 0.8 on the iOS 27 simulator).
/// The speed at a rate is the duration of speech at the default rate divided by the duration at
/// that rate, both without leading and trailing silence. Runs: macOS 27.2.1 (26B131) and the iOS 27.0
/// simulator (24A434) with Xcode 27.3, which gave the same curve, and macOS 26.7.3 (25G342) on the
/// GitHub macOS 26 runner. The iOS 26 simulators rendered nothing, so iOS 26 is assumed to follow
/// macOS 26, and every earlier OS too, unmeasured.
///
/// Two voice families, each with one curve above the default (the same on 26 and 27) and one below
/// it per OS:
///
/// - Standard: the compact and super-compact voices (Anna `de-DE`, Samantha `en-US`, Daniel `en-GB`;
///   within 0.5 % of each other). Their speed moves in steps: below the default only 1/1.1, 1/1.2 …
///   of the normal speed (down to 1/1.8 on 27, 1/2 on 26), above it steps 4 to 8 % apart. Each point
///   is the middle of the rate interval that gives one step, so a speed between two steps lands on
///   one of them, within about 5 % from the declared minimum to 2. On 27 the slowest speed is 0.556,
///   so 0.5 is not reachable there (`minimumRelativeSpeed`).
/// - Eloquence (`com.apple.eloquence.*`; Reed and Sandy `de-DE`, Flo `en-US`): a different curve
///   (11 times at rate 1, 0.415 at rate 0 on 27 and 0.368 on 26); the standard points would make
///   0.6 about 0.43 for them.
///
/// Not measured, and mapped as standard: enhanced and premium voices (none were installed) and the
/// MacinTalk voices (`com.apple.speech.synthesis.voice.*`, novelty voices included). Fred treats
/// exactly 0.5 as its own default and follows a third curve elsewhere, running about 10 to 20 %
/// faster than requested with these points. A future OS can change any curve; re-measure then.
///
/// 1 maps to exactly `AVSpeechUtteranceDefaultSpeechRate`. The result is clamped to the platform's
/// minimum and maximum rate; the declared range keeps requests inside the measured points.
enum AppleSpeechRate {
    typealias Point = (speed: Double, rate: Float)

    /// Whether this OS has the curves measured on 27 (true) or on 26 (false).
    static var hasOS27Curves: Bool {
        if #available(iOS 27, macOS 27, *) { return true }
        return false
    }

    /// The slowest relative speed the declared range offers: the standard voices reach 0.556 at
    /// the minimum rate on 27 and 0.501 on 26.
    static func minimumRelativeSpeed(os27: Bool = hasOS27Curves) -> Double {
        os27 ? 0.6 : 0.5
    }

    /// Standard voices from 1 up, on 26 and 27.
    static let standardUpper: [Point] = [
        (1.038, 0.5075), (1.078, 0.5175), (1.122, 0.525), (1.182, 0.5325), (1.235, 0.54), (1.293, 0.55),
        (1.357, 0.5625), (1.427, 0.575), (1.505, 0.59), (1.592, 0.605), (1.715, 0.6225), (1.829, 0.645),
        (1.959, 0.665), (2.109, 0.6875), (2.284, 0.72), (2.489, 0.76), (2.806, 0.8125), (3.125, 0.87),
        (3.521, 0.93), (4.04, 1)
    ]

    /// Standard voices below 1, OS 27.
    static let standardLower27: [Point] = [
        (0.556, 0), (0.589, 0.035), (0.625, 0.075), (0.667, 0.1225), (0.715, 0.18), (0.770, 0.2475),
        (0.833, 0.3175), (0.909, 0.4025)
    ]

    /// Standard voices below 1, OS 26.
    static let standardLower26: [Point] = [
        (0.501, 0), (0.527, 0.03), (0.556, 0.06), (0.589, 0.09), (0.626, 0.13), (0.667, 0.17), (0.715, 0.22),
        (0.770, 0.28), (0.834, 0.34), (0.909, 0.41)
    ]

    /// Eloquence voices from 1 up, on 26 and 27.
    static let eloquenceUpper: [Point] = [
        (1.089, 0.52), (1.191, 0.54), (1.316, 0.56), (1.494, 0.58), (1.616, 0.6), (1.795, 0.62), (1.959, 0.64),
        (2.125, 0.66), (2.432, 0.68), (2.936, 0.72), (3.811, 0.78), (5.152, 0.84), (6.801, 0.9), (11.098, 1)
    ]

    /// Eloquence voices below 1, OS 27.
    static let eloquenceLower27: [Point] = [
        (0.415, 0), (0.449, 0.06), (0.488, 0.1), (0.526, 0.14), (0.571, 0.2), (0.618, 0.24), (0.672, 0.28),
        (0.725, 0.32), (0.788, 0.38), (0.855, 0.42), (0.927, 0.46)
    ]

    /// Eloquence voices below 1, OS 26.
    static let eloquenceLower26: [Point] = [
        (0.368, 0), (0.383, 0.02), (0.398, 0.04), (0.415, 0.06), (0.431, 0.09), (0.467, 0.12), (0.487, 0.14),
        (0.507, 0.16), (0.526, 0.19), (0.570, 0.22), (0.595, 0.24), (0.617, 0.26), (0.644, 0.29), (0.699, 0.32),
        (0.725, 0.34), (0.758, 0.36), (0.787, 0.39), (0.854, 0.42), (0.885, 0.45), (0.963, 0.48)
    ]

    private static let normal: Point = (1, AVSpeechUtteranceDefaultSpeechRate)

    /// The measured points for the voice with this identifier, both values strictly increasing.
    static func points(voiceIdentifier: String, os27: Bool = hasOS27Curves) -> [Point] {
        if voiceIdentifier.hasPrefix("com.apple.eloquence.") {
            return (os27 ? eloquenceLower27 : eloquenceLower26) + [normal] + eloquenceUpper
        }
        return (os27 ? standardLower27 : standardLower26) + [normal] + standardUpper
    }

    /// The `AVSpeechUtterance.rate` that speaks `relativeSpeed` times the voice's normal speed.
    static func utteranceRate(relativeSpeed: Double, voiceIdentifier: String, os27: Bool = hasOS27Curves) -> Float {
        guard relativeSpeed.isFinite, relativeSpeed != 1 else { return AVSpeechUtteranceDefaultSpeechRate }
        let points = points(voiceIdentifier: voiceIdentifier, os27: os27)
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
