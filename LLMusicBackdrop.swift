import UIKit
import Metal
import os.log
import MediaCoreUI

// Ask the system compositor for one finished album background per track.
// No live Metal surface, audio analysis, screen capture or per-frame work.
@objc(LLMusicBackdrop)
final class LLMusicBackdrop: NSObject {
    private static let framework = "/System/Library/PrivateFrameworks/MediaCoreUI.framework/MediaCoreUI"
    private static let compatible: Bool = {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        guard os.majorVersion == 17, os.minorVersion == 3, os.patchVersion == 1,
              let library = dlopen(framework, RTLD_LAZY | RTLD_LOCAL) else { return false }
        defer { dlclose(library) }
        let prefix = "$s11MediaCoreUI8BackdropO"
        let snapshot = prefix + "17CompositeRendererC8snapshot13configurationSo7UIImageCAC21SnapshotConfigurationV_tYaKFZ"
        let symbols = [
            snapshot, snapshot + "Tu",
            prefix + "17CompositeRendererCMa",
            prefix + "21SnapshotConfigurationVMa",
            prefix + "21SnapshotConfigurationV5image4size5scale6offset15traitCollectionAESo7UIImageCSg_So6CGSizeV0B8Graphics7CGFloatVSdSo07UITraitL0CtcfC"
        ]
        return symbols.allSatisfy { dlsym(library, $0) != nil }
    }()

    @MainActor @objc(renderImage:completion:)
    static func render(_ image: UIImage, completion: @escaping (UIImage?) -> Void) {
        guard Bundle.main.bundleIdentifier == "com.apple.Music", compatible,
              MTLCreateSystemDefaultDevice() != nil,
              ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue else {
            os_log("LyricLockscreen Music background unavailable")
            completion(nil)
            return
        }
        Task { @MainActor in
            completion(await composite(image))
        }
    }

    @MainActor @inline(never)
    private static func composite(_ image: UIImage) async -> UIImage? {
        // Match Music's NowPlayingDataProvider. The renderer uses a square
        // background texture with screen scale and dark presentation traits.
        let config = Backdrop.SnapshotConfiguration(
            image: image, size: CGSize(width: 100, height: 100),
            scale: UIScreen.main.scale, offset: 0.0, traitCollection: UITraitCollection(userInterfaceStyle: .dark))
        do {
            return try await Backdrop.CompositeRenderer.snapshot(configuration: config)
        } catch {
            os_log("LyricLockscreen Music background error %{public}ld", (error as NSError).code)
            return nil
        }
    }
}
