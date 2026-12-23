import UIKit

/// What to call this device in the app's words: "iPhone" or "iPad", so text like
/// "saved on this iPad" is right on either.
enum Device {
    @MainActor static var name: String { isPad ? "iPad" : "iPhone" }
    /// The SF Symbol for this device.
    @MainActor static var symbol: String { isPad ? "ipad" : "iphone" }
    @MainActor static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
}
