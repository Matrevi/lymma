import Testing
import UIKit
@testable import LymmaPhone

@MainActor @Test func builtInAvatarsRemainSeparateFromTheRoomCharacterAndCustomPhoto() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let space = PersonalSpace(directory: folder)
    #expect(PresetAvatar.choices.map(\.id) == Array(0...12))
    #expect(PresetAvatar.current(space.avatar) == .mochi)
    #expect(PresetAvatar.imageName(.mochi) == "avatar-mochi")
    #expect(UIImage(named: PresetAvatar.imageName(.mochi)) != nil)
    for item in PresetAvatar.choices.reversed() {
        try PresetAvatar.apply(item, to: space)
        let stored = PersonalSpace(directory: folder)
        #expect(PresetAvatar.current(stored.avatar) == item)
    }
    #expect(space.avatar == nil)
    let photo = try #require(UIImage(named: "lymma-space-cover"))
    try space.replace(.avatar, with: ProfileCrop(kind: .avatar, size: photo.size).jpeg(from: photo))
    #expect(PresetAvatar.current(space.avatar) == nil)
    try space.replace(.avatar, with: nil)
    #expect(PersonalSpace(directory: folder).avatar == nil)
}

@MainActor @Test func avatarExportsOneSquareWithoutInterfaceChrome() throws {
    let data = try #require(AvatarViewer.exportImage(nil))
    let image = try #require(UIImage(data: data))
    #expect(image.size == CGSize(width: 720, height: 720))
    let source = try #require(UIImage(named: "lymma-space-cover"))
    let cropped = ProfileCrop(kind: .avatar, size: source.size).jpeg(from: source)
    let custom = try #require(UIImage(data: cropped))
    let saved = try #require(AvatarViewer.exportImage(custom))
    #expect(UIImage(data: saved)?.size == custom.size)
    #expect(data != saved)
}

@MainActor @Test func profileChangesReloadAndRemovalDoesNotAffectOtherImages() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let space = PersonalSpace(directory: folder)
    #expect(space.avatar == nil && space.cover == nil)
    let source = try #require(UIImage(named: "lymma-space-cover"))
    let avatar = ProfileCrop(kind: .avatar, size: source.size).jpeg(from: source)
    let cover = ProfileCrop(kind: .cover, size: source.size).jpeg(from: source)
    try space.replace(.avatar, with: avatar)
    try space.replace(.cover, with: cover)
    try space.setSignature("  再跑一圈。  ")
    let restored = PersonalSpace(directory: folder)
    #expect(restored.signature == "再跑一圈。")
    #expect(restored.avatar?.size == CGSize(width: 720, height: 720))
    #expect(restored.cover?.size == CGSize(width: 1440, height: 960))
    #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    #expect(throws: (any Error).self) { try restored.replace(.avatar, with: Data([1, 2])) }
    #expect(PersonalSpace(directory: folder).avatar != nil)
    try restored.replace(.avatar, with: nil)
    try restored.setSignature("  \n")
    let cleared = PersonalSpace(directory: folder)
    #expect(cleared.signature.isEmpty)
    #expect(cleared.avatar == nil && cleared.cover != nil)
    #expect(PersonalSpace().cover == nil)
}

@MainActor @Test func profileCropClampsBothAxesAndRespectsSignatureLimit() throws {
    let space = PersonalSpace()
    try space.setSignature(String(repeating: "🏃‍♀️", count: 70))
    #expect(space.signature.count == 60)
    for size in [CGSize(width: 1600, height: 640), CGSize(width: 600, height: 1400)] {
        for kind in [ProfileImageKind.avatar, .cover] {
            var crop = ProfileCrop(kind: kind, size: size)
            let original = crop.rect
            #expect(abs(original.midX - size.width / 2) < 0.01)
            #expect(abs(original.midY - size.height / 2) < 0.01)
            #expect(abs(original.width / original.height - kind.aspect) < 0.01)
            crop.zoom = 2
            crop = crop.panned(by: CGSize(width: -10000, height: 10000), viewportWidth: 300)
            #expect(abs(crop.rect.width * 2 - original.width) < 0.01)
            #expect(abs(crop.rect.maxX - size.width) < 0.01)
            #expect(abs(crop.rect.minY) < 0.01)
        }
    }
}

@MainActor @Test func unavailableProfileStorageKeepsThePreviousSignature() throws {
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try Data([0]).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    let space = PersonalSpace(directory: file)
    let previous = space.signature
    #expect(throws: (any Error).self) { try space.setSignature("新签名") }
    #expect(space.signature == previous)
}
