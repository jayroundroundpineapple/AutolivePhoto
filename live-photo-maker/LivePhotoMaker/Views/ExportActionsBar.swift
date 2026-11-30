import SwiftUI

struct ExportActionsBar: View {
    @ObservedObject var app: AppState
    @EnvironmentObject var l10n: L10n

    private var isExportDisabled: Bool {
        app.processor.isProcessing || (app.isImageMode && app.currentCategoryTemplates.isEmpty)
    }

    var body: some View {
        HStack(spacing: 20) {
            if app.processor.isProcessing {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: app.processor.progress)
                        .progressViewStyle(.linear).frame(width: 140)
                    Text(app.processor.statusMessage)
                        .font(.system(size: 10)).foregroundColor(.secondary)
                }
            } else if !app.processor.statusMessage.isEmpty {
                Text(app.processor.statusMessage)
                    .font(.system(size: 11)).foregroundColor(.secondary)
            }
            Spacer()
            Button(action: app.exportLivePhoto) {
                Label(l10n.createLivePhoto, systemImage: "livephoto").frame(width: 148, height: 28)
            }
            .buttonStyle(.borderedProminent).controlSize(.large).disabled(isExportDisabled)
            Button(action: app.exportAndImportToPhotos) {
                Label(l10n.saveToPhotos, systemImage: "photo.on.rectangle.angled").frame(width: 148, height: 28)
            }
            .buttonStyle(.bordered).controlSize(.large).disabled(isExportDisabled)
        }
    }
}
