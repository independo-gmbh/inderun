import AVFoundation
import Foundation
import XCTest
@testable import IndeRunAppleProviders

/// The relative speaking rate to `AVSpeechUtterance.rate` mapping, and on a host that can
/// synthesize, that the rendered audio really runs at the requested multiple of the normal speed.
final class AppleSpeechRateTests: XCTestCase {
    private let standard = "com.apple.voice.compact.de-DE.Anna"
    private let eloquence = "com.apple.eloquence.de-DE.Reed"

    private func rate(_ speed: Double, _ voice: String) -> Float {
        AppleSpeechRate.utteranceRate(relativeSpeed: speed, voiceIdentifier: voice)
    }

    func testNormalSpeedIsExactlyThePlatformDefault() {
        for voice in [standard, eloquence, "com.apple.speech.synthesis.voice.Fred"] {
            XCTAssertEqual(rate(1, voice), AVSpeechUtteranceDefaultSpeechRate, voice)
        }
    }

    func testPointsAreStrictlyIncreasingAndSpanThePlatformRange() {
        for points in [AppleSpeechRate.standardPoints, AppleSpeechRate.eloquencePoints] {
            for (low, high) in zip(points, points.dropFirst()) {
                XCTAssertLessThan(low.speed, high.speed)
                XCTAssertLessThan(low.rate, high.rate)
            }
            XCTAssertEqual(points.first?.rate, AVSpeechUtteranceMinimumSpeechRate)
            XCTAssertEqual(points.last?.rate, AVSpeechUtteranceMaximumSpeechRate)
            XCTAssertTrue(points.contains { $0.speed == 1 && $0.rate == AVSpeechUtteranceDefaultSpeechRate })
        }
    }

    func testMappingIsMonotonic() {
        for voice in [standard, eloquence] {
            var previous = rate(0.3, voice)
            for step in 31...500 {
                let next = rate(Double(step) / 100, voice)
                XCTAssertGreaterThanOrEqual(next, previous, "\(voice) at \(Double(step) / 100)")
                previous = next
            }
        }
    }

    func testMeasuredPointsMapToTheirRates() {
        XCTAssertEqual(rate(0.715, standard), 0.18, accuracy: 1e-6)
        XCTAssertEqual(rate(1.505, standard), 0.59, accuracy: 1e-6)
        XCTAssertEqual(rate(1.959, standard), 0.665, accuracy: 1e-6)
        XCTAssertEqual(rate(0.618, eloquence), 0.24, accuracy: 1e-6)
        XCTAssertEqual(rate(1.959, eloquence), 0.64, accuracy: 1e-6)
    }

    func testInterpolatesBetweenPoints() {
        // Halfway between (1.959, 0.665) and (2.109, 0.6875).
        XCTAssertEqual(rate(2.034, standard), 0.67625, accuracy: 1e-5)
        // The old linear mapping gave 1.0 (about 4 times the normal speed) for 2.
        XCTAssertLessThan(rate(2, standard), 0.7)
        XCTAssertGreaterThan(rate(0.6, standard), 0)
        XCTAssertLessThan(rate(0.6, standard), 0.1)
    }

    func testOnlyEloquenceVoicesUseTheEloquencePoints() {
        XCTAssertEqual(rate(0.7, eloquence), rate(0.7, "com.apple.eloquence.en-US.Flo"))
        XCTAssertNotEqual(rate(0.7, eloquence), rate(0.7, standard))
        XCTAssertEqual(rate(0.7, "com.apple.voice.super-compact.en-US.Samantha"), rate(0.7, standard))
        XCTAssertEqual(rate(0.7, "com.apple.voice.premium.de-DE.Anna"), rate(0.7, standard))
    }

    func testOutsideTheMeasuredSpeedsClampsToThePlatformRange() {
        for voice in [standard, eloquence] {
            XCTAssertEqual(rate(0.1, voice), AVSpeechUtteranceMinimumSpeechRate)
            XCTAssertEqual(rate(0, voice), AVSpeechUtteranceMinimumSpeechRate)
            XCTAssertEqual(rate(50, voice), AVSpeechUtteranceMaximumSpeechRate)
            XCTAssertEqual(rate(.infinity, voice), AVSpeechUtteranceDefaultSpeechRate)
            XCTAssertEqual(rate(.nan, voice), AVSpeechUtteranceDefaultSpeechRate)
        }
    }

    /// Renders one text at the declared ends and in between through the shipping runtime and
    /// checks that each runs at the requested multiple of the normal speed, within 12 % (the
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
        for speed in [0.6, 0.75, 1.5, 2] {
            let measured = normal / (try await duration(speed))
            XCTAssertEqual(measured / speed, 1, accuracy: 0.12, "requested \(speed), measured \(measured)")
        }
    }
}
