//
//  ScreenSimulationTests.swift
//  XKeyTests
//
//  Screen == engine invariant harness. A dumb client-side screen model applies
//  VNEngine.ProcessResult exactly like a compliant real client (AXDirectInjector /
//  synthetic events), then asserts screen.text == engine.getCurrentWord() after
//  EVERY keystroke. Any divergence is the class of bug that produced the Firefox
//  "dịch" → "diịch" desync (diff said one thing, engine believed another).
//

import XCTest
@testable import XKey

final class ScreenSimulationTests: XCTestCase {
    /// Dumb screen model: applies ProcessResult exactly like a compliant client.
    /// Invariant: after EVERY keystroke, screen text == engine.getCurrentWord().
    /// Any divergence is the class of bug that produced Firefox "dịch"→"diịch".
    struct Screen {
        var text = ""
        mutating func apply(_ r: VNEngine.ProcessResult, keyChar: Character, engineOutput: String) {
            if r.shouldConsume {
                if r.backspaceCount > 0 { text.removeLast(min(r.backspaceCount, text.count)) }
                text += engineOutput   // converted from r.newCharacters
            } else {
                text.append(keyChar)
            }
        }
    }

    // Key sequences grouped by the classes the regression corpus covers:
    // ươ propagation, qu/gi onset, stop coda, cancel gesture (double key), English, case.
    static let corpus: [String] = [
        "truowngf", "nguowfi", "dduowngf", "queen", "gioongs", "vieejt",
        "hoas", "hoaf", "toans", "bawns", "batj", "bawtj",
        "aa", "aaa", "ss", "dd", "ddd", "w", "ww",
        "google", "his", "windows", "javascript",
        "Vieejt", "TRUOWNGF",
    ]

    /// Real conversion APIs (verified in repo):
    /// - char → keyCode: `VietnameseData.keyCode(for: ch)` (VietnameseData.swift:686)
    /// - VNCharacter → String: `$0.unicode(codeTable: .unicode)` (pattern from
    ///   KeyboardEventHandler.swift:273-275)
    private func emit(_ r: VNEngine.ProcessResult) -> String {
        r.newCharacters.map { $0.unicode(codeTable: .unicode) }.joined()
    }

    /// Types `seq` key-by-key into a fresh engine/screen pair and asserts the
    /// invariant after every key. Shared by the corpus test and the minimal
    /// known-desync repro below.
    private func assertInvariant(typing seq: String) {
        let engine = VNEngine()
        var screen = Screen()
        for ch in seq {
            let r = engine.processKey(character: ch,
                                      keyCode: CGKeyCode(VietnameseData.keyCode(for: ch) ?? 0),
                                      isUppercase: ch.isUppercase)
            screen.apply(r, keyChar: ch, engineOutput: emit(r))
            XCTAssertEqual(screen.text, engine.getCurrentWord(),
                           "diverged typing '\(seq)' at '\(ch)'")
        }
    }

    func testScreenTracksEngineOnCorpus() {
        for word in Self.corpus {
            assertInvariant(typing: word)
        }
    }

    /// 'w' after a vowel pair that cannot take a horn/breve stays a literal letter, so the
    /// buffer must record it. It used to be dropped: the screen showed "meow", the engine
    /// held "meo", and the next restore turned "meowing" into "mmeoing".
    func testLiteralWAfterRejectedHornAttachStaysInBuffer() {
        for word in ["iaw", "meow", "meowing", "seaworthy", "reawaken", "MEOWING"] {
            assertInvariant(typing: word)
        }
    }

    /// A rejected 'w' must leave the circumflex already on screen in the buffer too.
    func testRejectedHornAttachKeepsCircumflexInBuffer() {
        for word in ["eeaw", "seesaw", "hereaway"] {
            assertInvariant(typing: word)
        }
    }

    /// The ưo -> ươ auto-fix must not put a horn on the 'u' of "qu".
    func testQuOnsetNeverTakesHornFromAutoFix() {
        for word in ["quonwr", "quonrw", "quownr", "quowrn"] {
            assertInvariant(typing: word)
        }
    }

    /// "ưou" + consonant is not Vietnamese: the ưo -> ươ auto-fix must leave it alone.
    func testHornAutoFixSkipsThreeVowelGroup() {
        for word in ["wourn", "wournil", "woufnc", "worumu"] {
            assertInvariant(typing: word)
        }
    }

    /// With the wrong buffer ("qưởn") the dictionary rejected the word and undid it on space.
    func testQuonWithHookSurvivesDictionaryCheckOnSpace() {
        let engine = VNEngine()
        engine.vCheckSpelling = 1
        engine.vRestoreIfWrongSpelling = 1
        engine.spellCheckVerdictOverride = { $0 == "quởn" }
        for ch in "quonwr" {
            _ = engine.processKey(character: ch, keyCode: CGKeyCode(VietnameseData.keyCode(for: ch) ?? 0),
                                  isUppercase: false)
        }
        let result = engine.processWordBreak(character: " ")
        XCTAssertFalse(result.shouldConsume, "restored to '\(emit(result))'")
    }

    /// VNI 7 takes the same path; the buffer must hold the digit typed, not the mapped 'w'.
    func testLiteralVniDigitAfterRejectedHornAttachStaysInBuffer() {
        let engine = VNEngine()
        engine.vInputType = 1
        for ch in "meo7" {
            _ = engine.processKey(character: ch, keyCode: CGKeyCode(VietnameseData.keyCode(for: ch) ?? 0),
                                  isUppercase: false)
        }
        XCTAssertEqual(engine.getCurrentWord(), "meo7")
    }

    /// Backspacing over that literal 'w' removes only the 'w', and the word stays editable.
    func testBackspaceAfterLiteralWKeepsVowels() {
        let engine = VNEngine()
        for ch in "meow" {
            _ = engine.processKey(character: ch, keyCode: CGKeyCode(VietnameseData.keyCode(for: ch) ?? 0),
                                  isUppercase: false)
        }
        XCTAssertFalse(engine.processBackspace().shouldConsume)
        XCTAssertEqual(engine.getCurrentWord(), "meo")
        _ = engine.processKey(character: "f", keyCode: CGKeyCode(VietnameseData.KEY_F), isUppercase: false)
        XCTAssertEqual(engine.getCurrentWord(), "mèo")
    }

    /// Deterministic LCG — no Date/Random so failures replay exactly.
    struct LCG { var s: UInt64
        mutating func next(_ n: Int) -> Int { s = s &* 6364136223846793005 &+ 1442695040888963407; return Int(s >> 33) % n } }

    /// Over random input in every input method: the screen tracks the engine, and a
    /// replacement never deletes a letter only to type the same letter back, nor injects
    /// a key the OS could have typed itself.
    func testReplacementsAreMinimalFuzz() {
        let keys = Array("aeiouydtsfrxjwzbcghklmnpqv[]0123456789")
        var problems: [String] = []
        for method in InputMethod.allCases {
            var rng = LCG(s: 0x5EED)
            for iteration in 0..<1000 {
                let engine = VNEngine()
                var settings = VNEngine.EngineSettings()
                settings.inputMethod = method
                settings.spellCheckEnabled = iteration % 2 == 0
                engine.updateSettings(settings)
                var screen = Screen()
                var typed = ""
                for _ in 0..<(2 + rng.next(9)) {
                    let key = keys[rng.next(keys.count)]
                    let isUppercase = key.isLetter && rng.next(8) == 0
                    let ch = isUppercase ? Character(key.uppercased()) : key
                    // The host never sends word-break characters to processKey.
                    if VNEngine.isWordBreak(character: ch, inputMethod: method) { continue }
                    typed.append(ch)
                    let before = screen.text
                    let r = engine.processKey(character: ch,
                                              keyCode: CGKeyCode(VietnameseData.keyCode(for: ch) ?? 0),
                                              isUppercase: isUppercase)
                    screen.apply(r, keyChar: ch, engineOutput: emit(r))
                    let word = engine.getCurrentWord()
                    // A bracket that forms no letter ends the word, so there is nothing to compare.
                    if word.isEmpty, "[]".contains(ch) { break }
                    if screen.text != word {
                        problems.append("\(method) '\(typed)': screen='\(screen.text)' engine='\(word)'")
                        break
                    }
                    if r.shouldConsume, r.backspaceCount > 0,
                       let deleted = before.suffix(r.backspaceCount).first, deleted == emit(r).first {
                        problems.append("\(method) '\(typed)': retyped '\(deleted)' of '\(before)'")
                        break
                    }
                    if r.shouldConsume, r.backspaceCount == 0, emit(r) == String(ch) {
                        problems.append("\(method) '\(typed)': injected plain key '\(ch)'")
                        break
                    }
                }
            }
        }
        XCTAssertTrue(problems.isEmpty, "\(problems.count) problems: \(problems.prefix(5))")
    }

    /// One recorded divergence: screen.text != engine.getCurrentWord() right
    /// after processing `key`.
    private struct Divergence {
        let seq: String
        let key: Character
        let screen: String
        let engineWord: String
    }

    func testScreenTracksEngineFuzz() {
        // Fixed seed 0x5EED, 2000 iterations: no Date/Random so failures replay
        // exactly. Does NOT assert per-key — instead collects every divergence
        // and asserts there is none below. Once a word's screen and
        // engine have diverged, every following key in that word trivially
        // stays diverged too (same root cause, not new evidence), so only the
        // FIRST divergence per iteration is recorded.
        var divergences: [Divergence] = []
        let keys = Array("aeiouydtsfrxjwbcghklmnpq")
        var rng = LCG(s: 0x5EED)
        for _ in 0..<2000 {
            let engine = VNEngine()
            var screen = Screen()
            var typed = ""
            let len = 2 + rng.next(9)
            keyLoop: for _ in 0..<len {
                let ch = keys[rng.next(keys.count)]
                typed.append(ch)
                let r = engine.processKey(character: ch,
                                          keyCode: CGKeyCode(VietnameseData.keyCode(for: ch) ?? 0),
                                          isUppercase: false)
                screen.apply(r, keyChar: ch, engineOutput: emit(r))
                let engineWord = engine.getCurrentWord()
                if screen.text != engineWord {
                    divergences.append(Divergence(seq: typed, key: ch, screen: screen.text, engineWord: engineWord))
                    break keyLoop
                }
            }
        }

        XCTAssertTrue(divergences.isEmpty,
                      "desyncs: \(divergences.prefix(5).map { "'\($0.seq)' at '\($0.key)': screen='\($0.screen)' engine='\($0.engineWord)'" })")
    }
}

/// Undo of a double-letter transform (the third "d" in "ddd", which turns "đ" back
/// into "dd") must not leave the consumed modifier keystroke in the restore record.
/// Otherwise restore-on-wrong-spelling replays one key too many: typing "d d d o s"
/// shows "ddó" on screen but restores to "dddos" instead of "ddos".
final class DoubleLetterUndoRestoreTests: XCTestCase {
    private func rawKeystrokes(after typing: String) -> String {
        let engine = VNEngine()
        for ch in typing {
            _ = engine.processKey(character: ch,
                                  keyCode: CGKeyCode(VietnameseData.keyCode(for: ch) ?? 0),
                                  isUppercase: ch.isUppercase)
        }
        return engine.buffer.getKeystrokeSequence().reduce(into: "") { result, keystroke in
            if let char = VNEngine.keyCodeToChar(keystroke.keyCode) {
                result.append(keystroke.isCaps ? Character(String(char).uppercased()) : char)
            }
        }
    }

    func testDdUndoDropsConsumedModifierFromRestoreRecord() {
        XCTAssertEqual(rawKeystrokes(after: "ddd"), "dd",
                       "third 'd' undoes 'đ'; screen shows \"dd\" so restore must replay \"dd\"")
        XCTAssertEqual(rawKeystrokes(after: "dddos"), "ddos",
                       "screen shows \"ddó\"; restoring wrong spelling must give back \"ddos\"")
    }

    /// The other undo gestures deliberately KEEP the cancelled modifier, so this is not
    /// generalised to them. A tone key never reaches the screen, so its record is what
    /// heals the swallowed keystroke: "address" (a,d,d,r,e,s,s) shows "ađres" and must
    /// restore with both "s". Repeated vowels feed the same record to the
    /// three-identical-keystrokes English heuristic ("baaas" → "baas").
    func testToneUndoKeepsBothKeystrokes() {
        XCTAssertEqual(rawKeystrokes(after: "ass"), "ass",
                       "a tone key is swallowed by the screen — restore replays both 's'")
    }

    func testTransformsWithoutUndoStillRestoreEveryKeystroke() {
        for (typed, expected) in [("ddos", "ddos"), ("aas", "aas"), ("uw", "uw"), ("oow", "oow")] {
            XCTAssertEqual(rawKeystrokes(after: typed), expected,
                           "'\(typed)' has no undo — restore must replay all of its keys")
        }
    }
}
