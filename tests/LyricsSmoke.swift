import Foundation

@main
struct LyricsSmoke {
    static func main() throws {
        let lyrics = try require(Lyrics.parse("""
        [ti:测试]
        [offset:100]
        [00:01.20][00:03.02]第一句
        [00:02.30]第二句
        [00:03.02]下一行
        [00:04.00]
        """, source: "test"))
        assert(lyrics.lines.count == 4)
        assert(abs(lyrics.lines[0].time - 1.30) < 0.0001)
        assert(lyrics.lines[2].text == "第一句\n下一行")
        assert(lyrics.lines[3].text.isEmpty)
        assert(lyrics.index(at: 1) == nil)
        assert(lyrics.index(at: 2.5) == 1)
        var delayed = lyrics
        delayed.adjustment = 0.4
        assert(delayed.index(at: 2.5) == 0)
        let plain = try require(Lyrics.parse("只是一行\n第三行", source: "test"))
        assert(plain.lines.isEmpty && plain.plain == "只是一行\n第三行")
        assert(Lyrics.parse("[ar:演唱者]", source: "test") == nil)
        assert(clock(3661) == "1:01:01")
        print("Native lyrics parser and timing checks passed.")
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw AppProblem("Missing test fixture value") }
        return value
    }
}
