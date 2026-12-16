import SwiftUI

struct PhotoSimilaritySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(JourneyLibrary.self) private var library
    @State private var completed = 0
    @State private var total = 0
    @State private var result: PhotoSimilarityResult?
    @State private var failed = false

    let source: PhotoContext
    let onOpenPhoto: (PhotoSelection) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    JourneyImage(source: source.photo.imageSource(archiveFolder: library.archiveFolder), limit: 160)
                        .frame(width: 65, height: 47)
                        .clipShape(.rect(cornerRadius: Darkroom.Radius.small))
                        .accessibilityHidden(true)
                    Text(source.photo.name)
                        .font(Darkroom.font(Darkroom.Typo.body))
                        .lineLimit(1)
                    Spacer()
                }
                .padding()

                Divider()

                if let result {
                    results(result)
                } else if failed {
                    status("无法读取这张照片", icon: "exclamationmark.circle")
                } else {
                    VStack {
                        if total > 0 {
                            ProgressView(value: Double(completed), total: Double(total)) {
                                Text("正在比较本机照片")
                            } currentValueLabel: {
                                Text("\(completed) / \(total)").monospacedDigit()
                            }
                        } else {
                            ProgressView("正在读取照片")
                        }
                    }
                    .frame(maxWidth: 280)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                }
            }
            .navigationTitle("相似照片")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .task(id: source.id) { await search() }
        #if os(macOS)
        .frame(minWidth: 490, idealWidth: 630, minHeight: 350, idealHeight: 480)
        #endif
    }

    private func results(_ result: PhotoSimilarityResult) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if result.matches.isEmpty {
                status("没有找到相近画面", icon: "photo.on.rectangle.angled")
            } else {
                let layout = GridItem(.adaptive(minimum: 135), spacing: 13)
                ScrollView {
                    LazyVGrid(columns: [layout], alignment: .leading, spacing: 16) {
                        ForEach(Array(result.matches.enumerated()), id: \.element.id) { index, context in
                            Button {
                                onOpenPhoto(PhotoSelection(sequence: result.matches, index: index))
                                dismiss()
                            } label: {
                                CatalogPhotoCard(context: context, subtitle: context.journeyName)
                            }
                            .buttonStyle(DarkroomPressStyle())
                            .contextMenu { PhotoReviewActions(photoID: context.id) }
                        }
                    }
                    .padding(16)
                }
            }

            HStack {
                if result.totalMatches > result.matches.count {
                    Text("显示 \(result.matches.count) 张，共 \(result.totalMatches) 张")
                } else {
                    Text("找到 \(result.totalMatches) 张")
                }
                Spacer()
                if result.unreadableCount > 0 {
                    Text("\(result.unreadableCount) 张无法读取")
                }
            }
            .font(.system(size: Darkroom.Typo.caption).monospacedDigit())
            .foregroundStyle(Darkroom.inkSecondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Darkroom.surface)
        }
        .accessibilityIdentifier("similarity-results")
    }

    private func status(_ title: String, icon: String) -> some View {
        ContentUnavailableView(title, systemImage: icon)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func search() async {
        let candidates = library.catalog.entries.map(\.context)
        do {
            let matches = try await PhotoSimilarityIndex.shared.search(
                source: source, candidates: candidates, archiveFolder: library.archiveFolder
            ) { @MainActor done, count in
                guard !Task.isCancelled else { return }
                completed = done
                total = count
            }
            guard !Task.isCancelled else { return }
            result = matches
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
        }
    }
}

