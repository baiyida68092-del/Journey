#if os(macOS)
import SwiftUI

struct JourneyTitleEditor: View {
    @Environment(JourneyLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    let trip: Journey
    @State private var options: [String] = []
    @State private var proofs: [String: PrintedCover] = [:]
    @State private var selection: String?
    @State private var hovering: String?
    @State private var original = ""
    @State private var storedTitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                Text("换个名字").font(EditionMetrics.heading)
                Spacer()
                Text(original).font(EditionMetrics.label).lineLimit(1)
                    .foregroundStyle(EditionInk.soft)
                    .accessibilityLabel("原名，\(original)")
            }
            HStack(spacing: 16) {
                ForEach(options, id: \.self) { title in
                    proof(title)
                }
            }
            .frame(height: 174)
            HStack(spacing: 8) {
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(EditionButton(kind: .quiet))
                    .keyboardShortcut(.cancelAction)
                Button("保存") {
                    guard let selection, let current = library.journey(for: trip.id),
                          library.customTitles[current.id] == storedTitle else { return }
                    library.renameJourney(trip.id, to: selection)
                    dismiss()
                }
                .buttonStyle(EditionButton(kind: .ink))
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
            }
        }
        .padding(EditionMetrics.inset)
        .frame(width: 780)
        .foregroundStyle(EditionInk.text)
        .background(EditionInk.paper)
        .task(id: contrast) {
            if options.isEmpty {
                original = library.title(for: trip)
                storedTitle = library.customTitles[trip.id]
                options = library.alternativeTitles(for: trip)
            }
            guard let edition = await JourneyEdition.prepare(trip, override: library.customCovers[trip.id],
                                                              favorites: library.favorites, reviews: library.photoReviews),
                  !Task.isCancelled else { return }
            for title in options {
                let request = CoverRequest.make(trip: trip, edition: edition, library: library,
                                                large: false, highContrast: contrast == .increased,
                                                titleOverride: title)
                let printed = await JourneyCoverStudio.shared.printCover(request)
                guard !Task.isCancelled else { return }
                withAnimation(reduced ? nil : .easeOut(duration: 0.18)) { proofs[title] = printed }
            }
        }
        .onChange(of: library.customTitles[trip.id]) { _, value in
            if value != storedTitle { dismiss() }
        }
        .onChange(of: library.photoIndexRevision) { _, _ in
            if library.journey(for: trip.id) == nil { dismiss() }
        }
    }

    private func proof(_ title: String) -> some View {
        let chosen = selection == title
        return Button { selection = title } label: {
            ZStack {
                EditionInk.mount
                if let cover = proofs[title] {
                    CoverArtwork(cover: cover, preview: nil, leading: false, motion: .rest)
                } else {
                    Text(title).font(.system(size: 23, weight: .medium, design: .serif))
                        .multilineTextAlignment(.center).padding()
                }
            }
            .frame(width: 232, height: 174)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay {
                if chosen {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(EditionInk.vermilion, lineWidth: 2).padding(-4)
                }
            }
            .contentShape(Rectangle())
            .offset(y: !reduced && hovering == title && !chosen ? -3 : 0)
            .animation(reduced ? nil : .easeOut(duration: 0.16), value: hovering)
            .animation(reduced ? nil : .easeOut(duration: 0.14), value: chosen)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .onHover { inside in
            if inside { hovering = title }
            else if hovering == title { hovering = nil }
        }
    }
}
#endif
