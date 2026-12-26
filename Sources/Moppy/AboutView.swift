import SwiftUI
import MoppyCore

/// What this is, which version it is, and where it comes from.
struct AboutList: View {
    static let site = URL(string: "https://serializer.github.io/moppy/")!, repo = URL(string: "https://github.com/serializer/moppy")!
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "not installed" }
    private var fromHomebrew: Bool { Bundle.main.bundlePath.contains("/Cellar/") }
    @State private var copied = false
    @Environment(\.drawsImage) private var drawsImage

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 18) {
            Image(nsImage: Mark.icon(128)).resizable().frame(width: 84, height: 84).accessibilityHidden(true)
            Text("Moppy finds apps, tabs, servers and tools that are still running for no reason, shows how strained your Mac is, and stops things when you say so. It's free and open source.")
                .font(.system(size: 14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 520, alignment: .leading)
            }
            .padding(.bottom, 14).rise(0)
            Row(symbol: "shippingbox", title: "Version \(drawsImage ? "1.0" : Self.version)", detail: fromHomebrew ? "Installed with Homebrew. To update, run brew upgrade moppy." : "Built from source.") {
                HStack(spacing: 8) {
                    if fromHomebrew {
                        Button(copied ? "Copied" : "Copy command") {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString("brew update && brew upgrade moppy", forType: .string)
                            copied = true
                            Task { try? await Task.sleep(for: .seconds(1.8)); copied = false }
                        }.buttonStyle(PillStyle(kind: .quiet))
                    }
                    open("What's new", Self.repo.appending(path: "releases"))
                }
            }.rise(1)
            Row(symbol: "chevron.left.forwardslash.chevron.right", title: "Source code", detail: "github.com/serializer/moppy, under the MIT license.") { open("Open GitHub", Self.repo) }.rise(2)
            Row(symbol: "globe", title: "Website", detail: "serializer.github.io/moppy") { open("Open website", Self.site) }.rise(3)
            Row(symbol: "exclamationmark.bubble", title: "Problems and ideas", detail: "Tell us what went wrong, or what's missing. You need a GitHub account.") { open("Open issues", Self.repo.appending(path: "issues")) }.rise(4)
            Row(symbol: "hand.raised", title: "Privacy", detail: "Moppy sends nothing about your Mac anywhere. If you use Mole, it asks Homebrew once a day for Mole's latest version.") { EmptyView() }.rise(5)
        }
    }

    private func open(_ title: String, _ url: URL) -> some View {
        Button(title) { NSWorkspace.shared.open(url) }.buttonStyle(PillStyle(kind: .quiet)).help(url.absoluteString).accessibilityHint("Opens a web page")
    }
}
