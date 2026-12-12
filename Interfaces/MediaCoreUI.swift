// Build-time declarations only. This file emits a resilient Swift module,
// never an object file. iOS supplies the implementation at runtime.
import UIKit

public enum Backdrop {
    public struct SnapshotConfiguration {
        public init(image: UIImage?, size: CGSize, scale: CGFloat, offset: Double, traitCollection: UITraitCollection) { fatalError() }
    }
    public final class CompositeRenderer {
        public static func snapshot(configuration: SnapshotConfiguration) async throws -> UIImage { fatalError() }
    }
}
