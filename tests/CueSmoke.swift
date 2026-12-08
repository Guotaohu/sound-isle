import Foundation

/// Stand-in for the app's audio extension list (the real one lives in Media.swift, which needs AppKit).
enum Media { static let extensions: Set<String> = ["flac", "ape", "wav"] }

@main
struct CueSmoke {
    static func main() {
        let text = """
        REM GENRE Pop
        REM DATE 2015
        PERFORMER "陈奕迅"
        TITLE "准备中"
        FILE "陈奕迅.准备中.wav" WAVE
          TRACK 01 AUDIO
            TITLE "第一首"
            INDEX 01 00:00:00
          TRACK 02 AUDIO
            TITLE "第二首"
            PERFORMER "陈奕迅 & 嘉宾"
            INDEX 00 03:58:10
            INDEX 01 04:00:37
          TRACK 03 AUDIO
            TITLE "第三首"
            INDEX 01 08:12:00
        """
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        // Chinese CUE files are usually GBK: it must read the same as UTF-8.
        for data in [text.data(using: .utf8)!, text.data(using: gb18030)!] {
            let sheet = CueSheet.parse(CueSheet.decode(data))!
            precondition(sheet.title == "准备中" && sheet.performer == "陈奕迅" && sheet.date == "2015")
            precondition(sheet.files.count == 1 && sheet.files[0].name == "陈奕迅.准备中.wav")
            let entries = sheet.files[0].entries
            precondition(entries.count == 3)
            precondition(entries[1].title == "第二首" && entries[1].performer == "陈奕迅 & 嘉宾")
            precondition(abs(entries[1].start - (240 + 37.0 / 75)) < 0.0001)
            let plan = CueImport(audio: URL(fileURLWithPath: "/tmp/a.flac"), sheet: sheet, file: sheet.files[0], disc: 2)
            precondition(plan.songs.count == 3 && plan.songs[0].end == plan.songs[1].start && plan.songs[2].end == nil)
        }
        precondition(CueSheet.discNumber(in: "陈奕迅 - 准备中 CD2") == 2)
        precondition(CueSheet.discNumber(in: "Disc 1") == 1)
        precondition(CueSheet.discNumber(in: "第二张") == 2)
        precondition(CueSheet.discNumber(in: "准备中") == nil)
        print("CUE sheet checks passed.")
    }
}
