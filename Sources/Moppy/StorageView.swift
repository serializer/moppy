import SwiftUI
import MoppyCore

struct StorageList: View {
    @ObservedObject var model: Model
    @ObservedObject var storage: StorageModel
    @State private var explaining = false
    @State private var confirming = false
    @State private var expanded: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Group { if let tool = storage.tool { page(tool) } else { home } }
            .animation(still ? nil : .spring(duration: 0.35), value: storage.tool)
            .animation(still ? nil : .easeOut(duration: 0.2), value: storage.phase)
            .onAppear {
                storage.hasMole = Mole.isInstalled
                model.checkDisk(now: true)
            }
    }

    // MARK: Overview

    private var home: some View {
        let total = model.caches.reduce(0) { $0 + $1.size }
        return VStack(alignment: .leading, spacing: 0) {
            if total > 0 {
                HStack(spacing: 8) {
                    SectionTitle("Developer caches, \(size(total))")
                    if model.measuringDisk { ProgressView().controlSize(.mini) }
                }
                .padding(.bottom, 12)
                VStack(spacing: 9) { ForEach(Array(model.caches.prefix(8).enumerated()), id: \.element.name) { n, c in bar(c.name, c.size, of: model.caches[0].size).rise(n) } }.padding(.bottom, 26)
            } else if model.measuringDisk {
                HStack(spacing: 8) { ProgressView().controlSize(.mini); Text("Measuring your caches.").font(.system(size: 13)).foregroundStyle(.secondary) }.padding(.bottom, 16)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(Array(StorageModel.Tool.allCases.enumerated()), id: \.element) { n, t in
                    let locked = t.needsMole && !storage.hasMole
                    Button { storage.open(t) } label: {
                        Tile(dimmed: locked) { hovering in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: t.symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Tone.good.color).symbolEffect(.bounce, value: hovering).frame(width: 24, height: 22)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(t.title).font(.system(size: 14, weight: .semibold))
                                    Text(t.detail).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).offset(x: hovering ? 3 : 0).padding(.top, 3)
                            }
                        }
                    }
                    .buttonStyle(.plain).disabled(locked).rise(n + 3)
                }
            }
            mole.padding(.top, 18)
        }
    }

    private var mole: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(storage.setupFailed ? "Homebrew couldn't finish. Check your connection and try again."
                 : storage.settingUp ? "Homebrew is working. This can take a minute."
                 : storage.hasMole ? "Caches and disk browsing use Mole, a separate open-source tool."
                 : Mole.hasHomebrew ? "Clearing caches and browsing your disk need Mole, a free open-source tool."
                 : "Clearing caches and browsing your disk need Mole, which installs with Homebrew.")
                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button { explaining = true } label: { Image(systemName: "info.circle").font(.system(size: 13)) }
                .buttonStyle(IconButtonStyle()).help("What's Mole?").accessibilityLabel("What's Mole?")
                .popover(isPresented: $explaining, arrowEdge: .bottom) { about(.mole) }
            Spacer(minLength: 0)
            if storage.settingUp { ProgressView().controlSize(.small) }
            else if !storage.hasMole {
                if Mole.hasHomebrew { Button("Install Mole") { storage.setUpMole(update: false) { _ in model.scan() } }.buttonStyle(PillStyle(kind: .primary)) }
                else { Button("Get Homebrew") { NSWorkspace.shared.open(URL(string: "https://brew.sh")!) }.buttonStyle(PillStyle(kind: .primary)) }
            } else if let u = model.updates.first(where: { $0.formula == "mole" }) {
                Button("Update to \(u.version)") { storage.setUpMole(update: true) { if $0 { model.updates = [] } } }.buttonStyle(PillStyle(kind: .quiet))
            }
        }
    }

    private func about(_ c: Companion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What's \(c.name)?").font(.system(size: 14, weight: .semibold))
            Text(c.about).font(.system(size: 12)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            Text((c.installedVersion().map { "Version \($0) is installed. " } ?? "Not installed. ") + "License: \(c.license).")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            Button("See it on GitHub") { NSWorkspace.shared.open(c.page) }.buttonStyle(PillStyle(kind: .quiet))
        }
        .padding(16).frame(width: 300)
    }

    private func bar(_ name: String, _ bytes: UInt64, of most: UInt64) -> some View {
        HStack(spacing: 12) {
            Text(name).lineLimit(1).truncationMode(.middle).frame(width: 130, alignment: .leading)
            GeometryReader { g in Capsule().fill(Tone.good.color.opacity(0.75)).frame(width: max(4, g.size.width * Double(bytes) / Double(max(1, most)))) }.frame(height: 6)
            Text(size(bytes)).monospacedDigit().foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
        }
        .font(.system(size: 12)).accessibilityElement(children: .combine)
    }

    // MARK: One tool

    private func page(_ tool: StorageModel.Tool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button { confirming = false; storage.back() } label: { Image(systemName: "chevron.left") }.buttonStyle(IconButtonStyle()).help("Back to Storage").accessibilityLabel("Back to Storage")
                Text(tool.title).font(.system(size: 15, weight: .semibold))
            }
            .padding(.leading, -7).padding(.bottom, 10)
            switch storage.phase {
            case .busy(let message):
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text(message).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if !message.hasPrefix("Clearing"), !message.hasPrefix("Moving") { Button("Stop") { storage.stop() }.buttonStyle(PillStyle(kind: .quiet)) }
                }
                .padding(.vertical, 14)
            case .done(let message): outcome(message, DoneMark(color: Tone.good.color))
            case .failed(let message): outcome(message, Image(systemName: "exclamationmark.circle").foregroundStyle(Tone.fair.color).frame(width: 18))
            case .ready: EmptyView()
            }
            if tool.needsProjects, model.projectsFolder == nil {
                Text("Moppy needs to know where your projects are.").font(.system(size: 13)).foregroundStyle(.secondary).padding(.vertical, 10)
                Button("Search my Mac") { model.searchHome(); storage.scan() }.buttonStyle(PillStyle(kind: .primary))
            } else if tool == .usage { browser } else if tool == .caches { junk } else { list(tool) }
        }
    }

    private func outcome<I: View>(_ message: String, _ icon: I) -> some View {
        HStack(spacing: 10) {
            icon
            Text(message).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Scan again") { storage.scan() }.buttonStyle(PillStyle(kind: .quiet))
        }
        .padding(.vertical, 12)
    }

    private var isBusy: Bool { if case .busy = storage.phase { true } else { false } }

    private func tick(_ on: Bool, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 15)).foregroundStyle(on ? AnyShapeStyle(Tone.good.color) : AnyShapeStyle(.tertiary))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func entry(_ on: Bool, _ name: String, _ detail: String, _ bytes: UInt64, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            tick(on, name, action)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(size(bytes)).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
        }
        .opacity(on ? 1 : 0.6).padding(.vertical, 6)
    }

    @ViewBuilder private func list(_ tool: StorageModel.Tool) -> some View {
        if storage.items.isEmpty, storage.phase == .ready { Text("Nothing to remove.").font(.system(size: 13)).foregroundStyle(.secondary).padding(.vertical, 10) }
        if !storage.items.isEmpty, !isBusy {
            action(storage.chosen.isEmpty ? "Choose what to remove." : "\(storage.chosen.count) chosen, \(size(storage.chosenSize)).", "Move to Trash", storage.chosen.isEmpty,
                   tool == .worktrees ? "Branches and commits stay. Files git ignores, such as .env, go to the Trash too. Agent threads that used these folders will need new ones."
                       : "You can put them back until you empty the Trash.")
            if storage.items.count > 1 {
                Button(storage.chosen.count == storage.items.count ? "Select none" : "Select all") { storage.toggleAll() }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Tone.good.color).padding(.vertical, 4)
            }
            ForEach(storage.items) { i in entry(!storage.kept.contains(i.path), i.name, i.detail, i.size) { storage.toggle(i.path) } }
        }
        if tool == .worktrees, !isBusy, model.worktrees.unsaved > 0 {
            let n = model.worktrees.unsaved
            Text("\(n) more \(n == 1 ? "has" : "have") unsaved work, so \(n == 1 ? "it isn't" : "they aren't") listed.").font(.system(size: 12)).foregroundStyle(.secondary).padding(.vertical, 10)
        }
    }

    @ViewBuilder private var junk: some View {
        if storage.junk.isEmpty, storage.phase == .ready { Text("Nothing to clear.").font(.system(size: 13)).foregroundStyle(.secondary).padding(.vertical, 10) }
        if !storage.junk.isEmpty, !isBusy {
            action("About \(size(storage.chosenSize)) to clear.", "Clear", storage.chosenSize == 0 && !storage.emptyTrash,
                   "This deletes them for good. Apps rebuild most of these files. Unticked items are kept, now and next time.")
            ForEach(sections, id: \.name) { s in section(s.name, s.items) }
            HStack(spacing: 12) {
                tick(storage.emptyTrash, "Empty the Trash too") { storage.emptyTrash.toggle() }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Empty the Trash too").font(.system(size: 13))
                    Text("After this you can't put back anything Moppy moved there.").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 12)
        }
    }

    private var sections: [(name: String, items: [Junk])] {
        Dictionary(grouping: storage.junk, by: \.section).map { ($0.key, $0.value) }.sorted { a, b in a.items.reduce(0) { $0 + $1.size } > b.items.reduce(0) { $0 + $1.size } }
    }

    private func section(_ name: String, _ items: [Junk]) -> some View {
        let on = items.contains { !storage.kept.contains($0.path) }, open = expanded.contains(name)
        // Tiny files would bury the ones worth a decision.
        let shown = Array(items.filter { $0.size >= 10_000_000 }.prefix(40)), rest = items.count - shown.count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                tick(on, name) { if on { storage.kept.formUnion(items.map(\.path)) } else { storage.kept.subtract(items.map(\.path)) } }
                Button { if open { expanded.remove(name) } else { expanded.insert(name) } } label: {
                    HStack {
                        Text(name).font(.system(size: 13, weight: .medium))
                        Text("\(items.count) item\(items.count == 1 ? "" : "s")").font(.system(size: 12)).foregroundStyle(.secondary)
                        Spacer()
                        Text(size(items.filter { !on || !storage.kept.contains($0.path) }.reduce(0) { $0 + $1.size })).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).rotationEffect(.degrees(open ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint(open ? "Hides the items" : "Shows the items")
            }
            .padding(.vertical, 11)
            if open {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shown) { i in entry(!storage.kept.contains(i.path), i.name, i.folder, i.size) { storage.toggle(i.path) } }
                    if rest > 0 { Text("And \(rest) smaller item\(rest == 1 ? "" : "s").").font(.system(size: 12)).foregroundStyle(.secondary).padding(.vertical, 6) }
                }
                .padding(.leading, 27).padding(.bottom, 8)
            }
            Rectangle().fill(.primary.opacity(0.07)).frame(height: 1)
        }
        .animation(still ? nil : .spring(duration: 0.3), value: open)
    }

    private func action(_ summary: String, _ label: String, _ disabled: Bool, _ warning: String) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(confirming ? warning : summary).font(.system(size: 13, weight: confirming ? .regular : .medium)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            if confirming { Button("Cancel") { confirming = false }.buttonStyle(PillStyle(kind: .quiet)) }
            Button(label) {
                if confirming { confirming = false; storage.act { model.record($0) } } else { confirming = true }
            }
            .buttonStyle(PillStyle(kind: confirming ? .danger : .primary)).disabled(disabled)
        }
        .padding(14).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12)).padding(.bottom, 8)
    }

    // MARK: Disk browser

    private var browser: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                ForEach(Array(storage.trail.enumerated()), id: \.offset) { n, step in
                    if n > 0 { Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary) }
                    Button(step.name) { storage.go(to: n) }.buttonStyle(.plain).font(.system(size: 12, weight: n == storage.trail.count - 1 ? .medium : .regular))
                        .foregroundStyle(n == storage.trail.count - 1 ? .primary : .secondary).lineLimit(1).disabled(n == storage.trail.count - 1 || isBusy)
                }
            }
            .padding(.bottom, 8)
            if storage.usage.isEmpty, storage.phase == .ready { Text("This folder is empty.").font(.system(size: 13)).foregroundStyle(.secondary) }
            ForEach(storage.usage.prefix(60)) { e in
                HStack(spacing: 8) {
                    Button { storage.enter(e) } label: { bar(e.name, e.size, of: storage.usage[0].size).contentShape(Rectangle()) }
                        .buttonStyle(.plain).disabled(!e.isFolder).help(e.isWhole ? e.path : "\(e.path)\nPart of this folder couldn't be read, so it may be larger.")
                    Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: e.path)]) } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(IconButtonStyle()).help("Show in Finder").accessibilityLabel("Show \(e.name) in Finder")
                }
                .padding(.vertical, 1)
            }
        }
    }
}
