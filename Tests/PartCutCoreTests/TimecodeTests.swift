import XCTest
@testable import PartCutCore

final class TimecodeTests: XCTestCase {
    func testFormatZero() { XCTAssertEqual(Timecode.format(ms: 0), "00:00:00.000") }
    func testFormatMilliseconds() { XCTAssertEqual(Timecode.format(ms: 1), "00:00:00.001"); XCTAssertEqual(Timecode.format(ms: 999), "00:00:00.999") }
    func testFormatMinutesAndHours() {
        XCTAssertEqual(Timecode.format(ms: 61_250), "00:01:01.250")
        XCTAssertEqual(Timecode.format(ms: 3_723_004), "01:02:03.004")
    }
    func testFormatNegativeClampsToZero() { XCTAssertEqual(Timecode.format(ms: -500), "00:00:00.000") }
    func testFormatManyHours() { XCTAssertEqual(Timecode.format(ms: 100 * 3_600_000), "100:00:00.000") }

    func testParseFull() { XCTAssertEqual(Timecode.parse("00:01:30.250"), 90_250) }
    func testParseHours() { XCTAssertEqual(Timecode.parse("01:02:03.004"), 3_723_004) }
    func testParseMinutesSeconds() { XCTAssertEqual(Timecode.parse("02:05.5"), 125_500) }
    func testParseSecondsOnly() { XCTAssertEqual(Timecode.parse("45"), 45_000); XCTAssertEqual(Timecode.parse("90"), 90_000) }
    func testParseSecondsFraction() { XCTAssertEqual(Timecode.parse("7.25"), 7_250) }
    func testParseCommaDecimal() { XCTAssertEqual(Timecode.parse("00:00:01,5"), 1_500) }
    func testParseShortFractionPadsRight() { XCTAssertEqual(Timecode.parse("0:0:1.5"), 1_500); XCTAssertEqual(Timecode.parse("1.05"), 1_050) }
    func testParseTrimsWhitespace() { XCTAssertEqual(Timecode.parse("  00:00:02.000 \n"), 2_000) }
    func testParseRejectsGarbage() {
        for bad in ["", "abc", "1:2:3:4", "::", "00:00:00.", ".5", "00:00:00.1234", "-1", "1e3", "00:61:00", "01:00:60", "1:60", "٣"] {
            XCTAssertNil(Timecode.parse(bad), bad)
        }
    }
    func testRoundTrip() {
        for ms in [0, 1, 999, 1000, 59_999, 60_000, 3_599_999, 3_600_000, 86_399_999, 12_345_678] {
            XCTAssertEqual(Timecode.parse(Timecode.format(ms: ms)), ms)
        }
    }
    func testShort() {
        XCTAssertEqual(Timecode.short(ms: 7_900), "0:07")
        XCTAssertEqual(Timecode.short(ms: 725_000), "12:05")
        XCTAssertEqual(Timecode.short(ms: 3_723_000), "1:02:03")
    }
    func testSpoken() {
        XCTAssertEqual(Timecode.spoken(ms: 7_500), "7.5s")
        XCTAssertEqual(Timecode.spoken(ms: 65_000), "1m 05.0s")
        XCTAssertEqual(Timecode.spoken(ms: 125_400), "2m 05.4s")
        XCTAssertEqual(Timecode.spoken(ms: 3_723_000), "1h 02m 3s")
    }
}
