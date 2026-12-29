import AppKit
import Diagnosis
import SwiftUI

/// A still picture of the bunny, for the result card. The living one is `BunnyStage`.
struct Pet: View {
    let mood: Mood
    var body: some View {
        if let image = NSImage(contentsOf: Self.file("\(mood.rawValue).png")) {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit().accessibilityHidden(true)
        }
    }
    private static func file(_ name: String) -> URL {
        if let url = Bundle.main.resourceURL?.appendingPathComponent("pet/\(name)"), FileManager.default.fileExists(atPath: url.path) { return url }
        return URL(fileURLWithPath: "Resources/pet/\(name)")      // run from the project folder
    }
}
