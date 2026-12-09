import Foundation
import Testing
@testable import MouseKit

/// Real report descriptor of the UGREEN M571S (Bluetooth), read from ioreg. Declares Button usages 1–8.
private let ugreenM571S = Data(hexString:
    "05010902a10185010901a1000509190129081500250195087501810205010930" +
    "09311601f826ff07750c9502810609381581257f750895018106050c0a380281" +
    "06c0c005010906a1018502050719e029e7150025017501950881029501750881" +
    "0195057501050819012905910295017503910195067508150026ff0005071900" +
    "29ff8100c0050c0901a1018503150026ff0319002aff03751095018100c00501" +
    "0980a101850415002501750195030981098209838102950175058103c0")

@Test func buttonCountComesFromReportDescriptor() {
    #expect(DeviceMonitor.buttonCount(reportDescriptor: ugreenM571S) == 8)
}

@Test func buttonCountIgnoresUsagesOnOtherPages() {
    // Usage Page Button, Usage Min 1, Usage Max 3; then Usage Page Keyboard, Usage Max 0xFF.
    let d = Data(hexString: "050919012903" + "050729ff")
    #expect(DeviceMonitor.buttonCount(reportDescriptor: d) == 3)
    #expect(DeviceMonitor.buttonCount(reportDescriptor: Data()) == 0)
}

/// Other encodings real mice use, so detection isn't tuned to one brand's descriptor.
@Test(arguments: [
    ("05091901290515002501", 5),          // 1-byte Usage Max (typical 5-button mouse)
    ("0509190129101500250195107501", 16), // Usage Max 16 (common on Logitech-style descriptors)
    ("0509190a2a0c00", 12),               // 2-byte Usage Max
    ("1b010009002b07000900", 7),          // 4-byte extended usages: page 9 in the high bytes, no Usage Page item
    ("0509a4050119012908b4290a", 10),     // Push/Pop restores the Button page
    ("fe0300aabbcc05092904", 4),          // long item skipped
    ("050929", 0),                        // truncated item: stop, don't crash
])
func buttonCountHandlesDescriptorEncodings(hex: String, expected: Int) {
    #expect(DeviceMonitor.buttonCount(reportDescriptor: Data(hexString: hex)) == expected)
}

private extension Data {
    init(hexString: String) {
        var bytes: [UInt8] = []
        var i = hexString.startIndex
        while i < hexString.endIndex {
            let j = hexString.index(i, offsetBy: 2)
            bytes.append(UInt8(hexString[i..<j], radix: 16)!)
            i = j
        }
        self.init(bytes)
    }
}
