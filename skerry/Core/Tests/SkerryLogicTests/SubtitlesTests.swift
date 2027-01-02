import Foundation
import Testing
@testable import SkerryLogic

private let vtt = """
WEBVTT - Harbour walk
Kind: captions

STYLE
::cue { color: yellow }

NOTE written by hand
over two lines

intro
00:01.000 --> 00:04.500 align:start position:10%
<v Mara><i>Morning</i>, all.</v>
Mind the <c.warn>ropes</c> &amp; nets

01:02:03.250 --> 01:02:05.000
5 &lt; 6 &#x2014; a < b &amp;lt; caf&#233;&nbsp;&unknown;
"""

private let srt = """
1
00:00:01,000 --> 00:00:03,000
{\\an8}<font color="#fff">The tide</font>

2
00:00:02,500 --> 00:00:04,000
turns.
Slowly.
3
00:00:06,5 --> 00:00:07,000
No blank line before this one
"""

@Test func parsesWebVTT() throws {
    let s = try Subtitles(parsing: vtt)
    #expect(s.cues == [SubtitleCue(start: 1, end: 4.5, text: "Morning, all.\nMind the ropes & nets"),
                       SubtitleCue(start: 3723.25, end: 3725, text: "5 < 6 — a < b &lt; café\u{a0}&unknown;")])
    #expect(s.skippedCues == 0)
}

@Test func parsesSRT() throws {
    let s = try Subtitles(parsing: srt)
    #expect(s.cues.map(\.text) == ["The tide", "turns.\nSlowly.", "No blank line before this one"])
    #expect(s.cues[2].start == 6.5)
}

@Test func lineEndingsAndByteOrderMarkDoNotMatter() throws {
    let plain = try Subtitles(parsing: vtt).cues
    for eol in ["\r\n", "\r"] {
        let text = "\u{feff}" + vtt.replacingOccurrences(of: "\n", with: eol)
        #expect(try Subtitles(parsing: text).cues == plain)
        #expect(try Subtitles(data: Data(text.utf8)).cues == plain)
    }
    let srtCRLF = srt.replacingOccurrences(of: "\n", with: "\r\n")
    #expect(try Subtitles(data: #require(srtCRLF.data(using: .utf16))).cues.count == 3)
}

@Test func oldEncodingsAreRead() throws {
    let data = try #require("1\n00:00:01,000 --> 00:00:02,000\ncafé".data(using: .windowsCP1252))
    #expect(try Subtitles(data: data).cues.first?.text == "café")
}

@Test func numbersInsideTextAreKept() throws {
    let s = try Subtitles(parsing: "1\n00:00:01,000 --> 00:00:02,000\nCount:\n42\n\n2\n00:00:03,000 --> 00:00:04,000\nend")
    #expect(s.cues.map(\.text) == ["Count:\n42", "end"])
}

@Test func badCuesAreCountedAndEmptyOnesDropped() throws {
    let s = try Subtitles(parsing: "WEBVTT\n\n00:05.000 --> 00:02.000\nbackwards\n\n00:aa --> 00:03.000\nbroken\n\n00:06.000 --> 00:07.000\n<i></i>\n\n00:08.000 --> 00:09.000\nfine")
    #expect(s.cues.map(\.text) == ["fine"])
    #expect(s.skippedCues == 2)
}

@Test func otherFilesAreRefused() throws {
    #expect(throws: SubtitleError.notSubtitles) { try Subtitles(parsing: "<html>nope</html>") }
    #expect(throws: SubtitleError.notSubtitles) { try Subtitles(parsing: "") }
    #expect(try Subtitles(parsing: "WEBVTT").cues.isEmpty)
}

@Test func lookupHandlesOverlapAndEdges() {
    let s = Subtitles(cues: [SubtitleCue(start: 10, end: 12, text: "c"), SubtitleCue(start: 0, end: 20, text: "a"),
                             SubtitleCue(start: 1, end: 2, text: "b"), SubtitleCue(start: 30, end: 31, text: "d")])
    func at(_ t: Double, offset: Double = 0) -> String { s.cues(at: t, offset: offset).map(\.text).joined() }
    #expect(at(-1) == "" && at(0) == "a" && at(1) == "ab" && at(2) == "a" && at(11) == "ac" && at(20) == "" && at(30.5) == "d" && at(99) == "")
    #expect(at(31, offset: 1) == "d") // shown one second later
    #expect(at(29.5, offset: -0.5) == "d")
    #expect(s.text(at: 11) == "a\nc" && s.text(at: 25) == nil)
}

@Test func lookupAgreesWithAPlainScan() {
    var rng = SeededGenerator(11)
    let cues = (0..<400).map { i in
        let start = Double.random(in: 0..<300, using: &rng)
        return SubtitleCue(start: start, end: start + Double.random(in: 0.1..<20, using: &rng), text: "\(i)")
    }
    let s = Subtitles(cues: cues)
    for _ in 0..<500 {
        let t = Double.random(in: -5..<330, using: &rng)
        #expect(Set(s.cues(at: t)) == Set(cues.filter { $0.start <= t && t < $0.end }))
    }
}
