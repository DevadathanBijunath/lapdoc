import AppKit
import Diagnosis
import SwiftUI

/// The character. This is the only place that loads it. To swap it, replace the files in `Resources/pet`:
/// one SVG per state (healthy, tired, sick, very-sick, sleeping).
struct Pet: View {
    let mood: Mood
    var body: some View {
        if let image = NSImage(contentsOf: Self.file("\(mood.rawValue).svg")) {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit().accessibilityHidden(true)
        }
    }

    private static func file(_ name: String) -> URL {
        if let url = Bundle.main.resourceURL?.appendingPathComponent("pet/\(name)"), FileManager.default.fileExists(atPath: url.path) { return url }
        return URL(fileURLWithPath: "Resources/pet/\(name)")      // run from the project folder
    }
}
