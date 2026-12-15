import AVFoundation
import Foundation
import XCTest
@testable import IndeRunAppleProviders

/// The relative speaking rate to `AVSpeechUtterance.rate` mapping, and on a host that can
/// synthesize, that the rendered audio really runs at the requested multiple of the normal speed.
final class AppleSpeechRateTests: XCTestCase {
    private let standard = "com.apple.voice.compact.de-DE.Anna"
    private let eloquence = "com.apple.eloquence.de-DE.Reed"

    private func rate(_ speed: Double, _ voice: String, os27: Bool) -> Float {
        AppleSpeechRate.utteranceRate(relativeSpeed: speed, voiceIdentifier: voice, os27: os27)
    }

    func testNormalSpeedIsExactlyThePlatformDefault() {
        for os27 in [false, true] {
            for voice in [standard, eloquence, "com.apple.speech.synthesis.voice.Fred"] {
                XCTAssertEqual(rate(1, voice, os27: os27), AVSpeechUtteranceDefaultSpeechRate, "\(voice) os27 \(os27)")
            }
        }
        XCTAssertEqual(
            AppleSpeechRate.utteranceRate(relativeSpeed: 1, voiceIdentifier: standard), AVSpeechUtteranceDefaultSpeechRate
        )
    }

    func testPointsAreStrictlyIncreasingAndSpanThePlatformRange() {
        for os27 in [false, true] {
            for voice in [standard, eloquence] {
                let points = AppleSpeechRate.points(voiceIdentifier: voice, os27: os27)
                for (low, high) in zip(points, points.dropFirst()) {
                    XCTAssertLessThan(low.speed, high.speed, "\(voice) os27 \(os27)")
                    XCTAssertLessThan(low.rate, high.rate, "\(voice) os27 \(os27)")
                }
                XCTAssertEqual(points.first?.rate, AVSpeechUtteranceMinimumSpeechRate)
                XCTAssertEqual(points.last?.rate, AVSpeechUtteranceMaximumSpeechRate)
                XCTAssertTrue(points.contains { $0.speed == 1 && $0.rate == AVSpeechUtteranceDefaultSpeechRate })
            }
        }
    }

    func testMappingIsMonotonic() {
        for os27 in [false, true] {
            for voice in [standard, eloquence] {
                var previous = rate(0.3, voice, os27: os27)
                for step in 31...500 {
                    let next = rate(Double(step) / 100, voice, os27: os27)
                    XCTAssertGreaterThanOrEqual(next, previous, "\(voice) os27 \(os27) at \(Double(step) / 100)")
                    previous = next
                }
            }
        }
    }

    func testMeasuredPointsMapToTheirRates() {
        XCTAssertEqual(rate(0.715, standard, os27: true), 0.18, accuracy: 1e-6)
        XCTAssertEqual(rate(0.715, standard, os27: false), 0.22, accuracy: 1e-6)
        XCTAssertEqual(rate(1.505, standard, os27: true), 0.59, accuracy: 1e-6)
        XCTAssertEqual(rate(1.505, standard, os27: false), 0.59, accuracy: 1e-6)
        XCTAssertEqual(rate(1.959, standard, os27: true), 0.665, accuracy: 1e-6)
        XCTAssertEqual(rate(0.618, eloquence, os27: true), 0.24, accuracy: 1e-6)
        XCTAssertEqual(rate(0.617, eloquence, os27: false), 0.26, accuracy: 1e-6)
        XCTAssertEqual(rate(1.959, eloquence, os27: false), 0.64, accuracy: 1e-6)
    }

    func testInterpolatesBetweenPoints() {
        // Halfway between (1.959, 0.665) and (2.109, 0.6875).
        XCTAssertEqual(rate(2.034, standard, os27: true), 0.67625, accuracy: 1e-5)
        // The old linear mapping gave 1.0 (about 4 times the normal speed) for 2.
        XCTAssertLessThan(rate(2, standard, os27: true), 0.7)
        XCTAssertGreaterThan(rate(0.6, standard, os27: true), 0)
        XCTAssertLessThan(rate(0.6, standard, os27: true), 0.1)
        // On 26 the standard voices reach 0.5 only at the platform minimum.
        XCTAssertEqual(rate(0.5, standard, os27: false), AVSpeechUtteranceMinimumSpeechRate)
    }

    func testOnlyEloquenceVoicesUseTheEloquencePoints() {
        for os27 in [false, true] {
            XCTAssertEqual(rate(0.7, eloquence, os27: os27), rate(0.7, "com.apple.eloquence.en-US.Flo", os27: os27))
            XCTAssertNotEqual(rate(0.7, eloquence, os27: os27), rate(0.7, standard, os27: os27))
            XCTAssertEqual(rate(0.7, "com.apple.voice.super-compact.en-US.Samantha", os27: os27), rate(0.7, standard, os27: os27))
            XCTAssertEqual(rate(0.7, "com.apple.voice.premium.de-DE.Anna", os27: os27), rate(0.7, standard, os27: os27))
        }
    }

    func testOutsideTheMeasuredSpeedsClampsToThePlatformRange() {
        for os27 in [false, true] {
            for voice in [standard, eloquence] {
                XCTAssertEqual(rate(0.1, voice, os27: os27), AVSpeechUtteranceMinimumSpeechRate)
                XCTAssertEqual(rate(0, voice, os27: os27), AVSpeechUtteranceMinimumSpeechRate)
                XCTAssertEqual(rate(50, voice, os27: os27), AVSpeechUtteranceMaximumSpeechRate)
                XCTAssertEqual(rate(.infinity, voice, os27: os27), AVSpeechUtteranceDefaultSpeechRate)
                XCTAssertEqual(rate(.nan, voice, os27: os27), AVSpeechUtteranceDefaultSpeechRate)
            }
        }
    }

    /// Renders one text at the declared minimum, in between and at 2 through the shipping runtime
    /// and checks that each runs at the requested multiple of the normal speed, within 12 % (the
    /// standard voices move in steps of about 4 to 8 %, and the durations include the voice's
    /// leading and trailing silence). Skips when the host has no standard `en-US` voice or cannot
    /// synthesize.
    func testRenderedDurationFollowsTheRequestedRate() async throws {
        let runtime = SystemAppleSpeechRuntime()
        let candidates = ["com.apple.voice.compact.en-US.Samantha", "com.apple.voice.super-compact.en-US.Samantha"]
        guard let voice = candidates.lazy.compactMap({ runtime.voice(identifier: $0) }).first else {
            throw XCTSkip("No standard en-US Samantha voice on this host.")
        }
        let text = "The bus arrives in five minutes. Please get off at the stop by the town hall square, then walk "
            + "across the bridge to the old railway station, where a taxi is already waiting for you."

        func duration(_ speed: Double) async throws -> Double {
            let rendered: RenderedSpeech
            do {
                rendered = try await runtime.render(
                    text: text, voice: voice, controls: AppleSpeechControls(rate: speed), maxBytes: 16 << 20
                )
            } catch {
                throw XCTSkip("Speech synthesis is unavailable on this host: \(error)")
            }
            if rendered.samples.isEmpty { throw XCTSkip("The synthesizer rendered no audio on this host.") }
            return rendered.durationMs
        }

        let normal = try await duration(1)
        for speed in [AppleSpeechRate.minimumRelativeSpeed(), 0.75, 1.5, 2] {
            let measured = normal / (try await duration(speed))
            XCTAssertEqual(measured / speed, 1, accuracy: 0.12, "requested \(speed), measured \(measured)")
        }
    }
}
