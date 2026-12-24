//
//  TogWordTests.swift
//  TogTests
//

import Foundation
import Testing
@testable import Tog

@Suite("Tog selection")
struct TogWordTests {
    @Test("Dictionary excerpts keep definitions, phonetics and examples separate")
    func dictionary() {
        let article = """
        <html><entry>
        <span class="ph" dialect="BrE">test</span>
        <span class="ph" dialect="AmE">test</span>
        <span class="gramb group">
            <span><span class="ps">noun</span></span>
            <span class="semb sense">
                <span class="trgg group"><span class="trg"><span class="trans">测试</span></span></span>
                <span class="exg example"><span class="ex">a test</span><span class="trans">一项测试</span></span>
            </span>
        </span>
        <span class="gramb group">
            <span><span class="ps">verb</span></span>
            <span class="semb sense">
                <span class="trg item"><span class="trans">检验</span><span class="trans ty_pinyin">jiǎnyàn</span></span>
            </span>
        </span>
        </entry></html>
        """
        let entry = TogWord.parse([article])
        #expect(entry.phonetic == "/test/")
        #expect(entry.meanings == "n.  测试\nv.  检验")
        #expect(entry.example == "a test\n一项测试")
        #expect(TogWord.parse([]).meanings.isEmpty)
    }

    @Test("AX bounds use the primary screen origin, retaining exact dimensions on a display to the left")
    @MainActor
    func geometry() {
        let screen = CGRect(x: -1440, y: -180, width: 1440, height: 900)
        let bounds = CGRect(x: -525, y: 450, width: 67, height: 23)
        let selection = SelectionLookup.screenRect(bounds, primaryTop: 900)
        #expect(selection == CGRect(x: -525, y: 427, width: 67, height: 23))
        let pointer = CGPoint(x: -1250, y: 0)
        let word = SelectionLookup.placement(selection: selection, word: true, pointer: pointer, visible: screen)
        #expect(word.limit.width == 328 && word.limit.height <= 388)
        #expect(word.highlight && word.anchor == selection)
        for rect in [CGRect.zero, bounds.offsetBy(dx: 500, dy: 0), bounds.insetBy(dx: 0, dy: -30)] {
            let result = SelectionLookup.placement(
                selection: SelectionLookup.screenRect(rect, primaryTop: 900),
                word: true, pointer: pointer, visible: screen
            )
            #expect(!result.highlight)
        }
        let lines = CGRect(x: -1100, y: -80, width: 350, height: 125)
        let sentence = SelectionLookup.placement(selection: lines, word: false, pointer: pointer, visible: screen)
        #expect(sentence.limit.width == 348 && sentence.limit.height <= 388)
        #expect(!sentence.highlight && sentence.anchor.midX == lines.midX)
        #expect(sentence.edge == .maxY && sentence.anchor.maxY == lines.maxY)
        let missing = SelectionLookup.placement(selection: nil, word: true, pointer: pointer, visible: screen)
        #expect(!missing.highlight && missing.anchor.midX == pointer.x)
    }
}
