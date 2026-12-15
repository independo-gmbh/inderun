import AVFoundation
import Foundation
import XCTest

// TEMPORARY diagnostic (removed before merge): prints the AVSpeechUtterance.rate curve on the CI runner.
final class ZZRateSweepDiagnosticTests: XCTestCase {
    private final class Box: @unchecked Sendable { var frames = 0; var sampleRate = 0.0; var first = -1; var last = -1; var done = false }

    private func render(_ voice: AVSpeechSynthesisVoice, _ text: String, _ rate: Float?) -> Double {
        let synth = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.prefersAssistiveTechnologySettings = false
        if let rate { utterance.rate = rate }
        let box = Box()
        synth.write(utterance) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            if pcm.frameLength == 0 { box.done = true; return }
            box.sampleRate = pcm.format.sampleRate
            for index in 0..<Int(pcm.frameLength) {
                var value: Float = 0
                if let data = pcm.floatChannelData { value = abs(data[0][index]) } else if let data = pcm.int16ChannelData {
                    value = abs(Float(data[0][index]) / 32768)
                }
                if value > 0.01 {
                    if box.first < 0 { box.first = box.frames + index }
                    box.last = box.frames + index
                }
            }
            box.frames += Int(pcm.frameLength)
        }
        let deadline = Date().addingTimeInterval(30)
        while !box.done, Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        return box.first < 0 ? 0 : Double(box.last - box.first + 1) / box.sampleRate * 1000
    }

    func testPrintRateSweep() throws {
        print("SWEEP os \(ProcessInfo.processInfo.operatingSystemVersionString)")
        let all = AVSpeechSynthesisVoice.speechVoices()
        for voice in all where voice.language.hasPrefix("de") || voice.language == "en-US" {
            print("SWEEP voice-listed \(voice.identifier) \(voice.language) \(voice.quality.rawValue)")
        }
        let english = "The bus arrives in five minutes. Please get off at the stop by the town hall square, then walk "
            + "across the bridge to the old railway station, where a taxi is already waiting for you."
        let german = "Der Bus kommt in fünf Minuten. Bitte steigen Sie an der Haltestelle am Rathausplatz aus und gehen Sie "
            + "dann zu Fuß über die Brücke bis zum alten Bahnhof, wo bereits ein Taxi auf Sie wartet."
        let wanted = all.filter {
            $0.identifier.contains("compact.en-US.Samantha") || $0.identifier.contains("compact.de-DE.Anna")
                || $0.identifier.hasPrefix("com.apple.eloquence.en-US.Flo") || $0.identifier.contains("enhanced")
                || $0.identifier.contains("premium")
        }.filter { $0.language.hasPrefix("de") || $0.language == "en-US" }
        guard !wanted.isEmpty else { throw XCTSkip("no voices") }
        for voice in wanted {
            let text = voice.language.hasPrefix("de") ? german : english
            let reference = render(voice, text, nil)
            print("SWEEP \(voice.identifier),unset,\(reference)")
            for step in 0...50 {
                let rate = Float(step) * 0.02
                print("SWEEP \(voice.identifier),\(rate),\(render(voice, text, rate))")
            }
        }
    }
}
