import Testing
import UIKit

@MainActor @Test func phoneBrandHasAppIconAndTwoLockups() throws {
    let icons = try #require(Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any])
    let primary = try #require(icons["CFBundlePrimaryIcon"] as? [String: Any])
    #expect(primary["CFBundleIconName"] as? String == "AppIcon")
    let files = try #require(primary["CFBundleIconFiles"] as? [String])
    #expect(!files.isEmpty)

    func lockup(_ appearance: UIUserInterfaceStyle) throws -> Data {
        let traits = UITraitCollection(userInterfaceStyle: appearance)
        let image = try #require(UIImage(named: "LymmaBrand", in: .main, compatibleWith: traits))
        #expect(abs(image.size.width / image.size.height - 1710 / 414) < 0.02)
        return try #require(image.pngData())
    }
    let light = try lockup(.light)
    let dark = try lockup(.dark)
    #expect(light != dark)
}
