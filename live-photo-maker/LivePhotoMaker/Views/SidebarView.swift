import SwiftUI

struct SidebarView: View {
    @ObservedObject var app: AppState
    @EnvironmentObject var l10n: L10n

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(l10n.filesHeader)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                Spacer()
                Button(action: app.openVideoFile) {
                    Image(systemName: "plus.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .font(.system(size: 14))
                }.buttonStyle(.plain).help(l10n.addVideos)
            }
            .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 12)

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(Array(app.fileQueue.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 10) {
                            Image(systemName: item.isImage
                                ? (index == app.currentQueueIndex ? "photo.fill" : "photo")
                                : (index == app.currentQueueIndex ? "play.circle.fill" : "film"))
                                .foregroundColor(index == app.currentQueueIndex ? .accentColor : .secondary)
                                .font(.system(size: 13))
                            Text(item.name)
                                .font(.system(size: 12, weight: index == app.currentQueueIndex ? .medium : .regular))
                                .lineLimit(1).truncationMode(.middle)
                                .foregroundColor(index == app.currentQueueIndex ? .primary : .secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8)
                            .fill(index == app.currentQueueIndex ? Color.accentColor.opacity(0.18) : Color.clear))
                        .contentShape(Rectangle())
                        .onTapGesture { app.switchToFile(at: index) }
                        .contextMenu {
                            Button {
                                app.removeFromQueue(index: index)
                            } label: {
                                Label(l10n.removeFromList, systemImage: "minus.circle")
                            }
                            Button(role: .destructive) {
                                app.trashQueueFile(index: index)
                            } label: {
                                Label(l10n.moveToTrash, systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
            }
        }
        .frame(width: 200)
        .background(VisualEffectView(material: .sidebar, blendingMode: .behindWindow))
        .overlay(Rectangle().fill(.secondary.opacity(0.2)).frame(width: 0.5), alignment: .trailing)
        // ⌘⌫ → Move to Trash
        .background(
            Group {
                Button("") { app.trashQueueFile(index: app.currentQueueIndex) }
                    .keyboardShortcut(.delete, modifiers: .command)
                    .opacity(0).allowsHitTesting(false)
            }
            .disabled(app.currentQueueIndex < 0)
        )
    }
}
