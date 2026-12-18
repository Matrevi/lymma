import SwiftUI

struct CommunityComposer: View {
    let author: PostAuthor
    let add: (CommunityPost) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = PostDraft()
    @State private var preview: CommunityPost?

    var body: some View {
        NavigationStack {
            Group {
                if let preview {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                PostAvatar(author: author, size: 36)
                                Text(author.name).font(.headline)
                            }
                            StoryContent(post: preview)
                        }
                        .padding(18)
                    }
                } else {
                    Form {
                        Section {
                            TextField("标题（选填）", text: $draft.title)
                                .font(.headline)
                            TextField("分享今天的训练感受", text: $draft.text, axis: .vertical)
                                .lineLimit(4...10)
                                .accessibilityIdentifier("postBody")
                        }
                        Section("配图（选填）") { covers }
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Text("晨练小队 · 仅本次打开可见，不联网或附加训练记录。")
                        .font(.footnote)
                        .foregroundStyle(Palette.muted)
                    if let preview {
                        Button("添加到小队") {
                            add(preview)
                            dismiss()
                        }
                        .accessibilityIdentifier("confirmPost")
                        .buttonStyle(PrimaryAction())
                    } else {
                        Button("预览内容") { preview = draft.preview(by: author) }
                            .accessibilityIdentifier("previewPost")
                            .buttonStyle(PrimaryAction())
                            .disabled(!draft.canPreview)
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(.background)
            }
            .navigationTitle(preview == nil ? "撰写动态" : "发布预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                if preview != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button("修改") { self.preview = nil }
                    }
                }
            }
        }
    }

    private var covers: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(TrainingCover.allCases, id: \.self) { cover in
                    let selected = draft.cover == cover
                    Button { draft.cover = selected ? nil : cover } label: {
                        PostPhoto(cover: cover, square: true)
                            .frame(width: 80, height: 80)
                            .clipShape(.rect(cornerRadius: 12))
                            .overlay(alignment: .topTrailing) {
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(Palette.ink, Palette.sun)
                                        .font(.title2)
                                        .padding(4)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(cover.rawValue)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}
