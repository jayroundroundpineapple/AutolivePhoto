import SwiftUI

struct ImageTemplatesPanel: View {
    @ObservedObject var app: AppState
    @EnvironmentObject var l10n: L10n

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    private var activeTemplates: [ImageMotionTemplate] {
        app.currentCategoryTemplates
    }

    var body: some View {
        GlassCard(cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 12) {
                headerRow
                categoryTabsRow
                if activeTemplates.isEmpty {
                    emptyCategoryCard
                } else {
                    templateGrid
                    durationRow
                    aiEngineRow
                    batchActionsRow
                }
            }
            .padding(14)
        }
        .sheet(isPresented: $app.showGeminiSettings) {
            geminiSettingsSheet
        }
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(spacing: 8) {
            Label(
                activeTemplates.isEmpty
                    ? l10n.templatesEmptyTitle
                    : l10n.templatesHeader(count: activeTemplates.count),
                systemImage: "sparkles"
            )
            .font(.system(size: 13, weight: .semibold))
            Text(app.useGeminiAIForTemplates && app.hasGeminiAPIKey ? l10n.engineAIBadge : l10n.engineLocalBadge)
                .font(.system(size: 10, weight: .bold))
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background((app.useGeminiAIForTemplates && app.hasGeminiAPIKey ? Color.purple : Color.green).opacity(0.18))
                .foregroundColor(app.useGeminiAIForTemplates && app.hasGeminiAPIKey ? .purple : .green)
                .clipShape(Capsule())
            Spacer()
            if app.isRenderingPreview {
                ProgressView().controlSize(.small)
            }
            Button {
                app.showGeminiSettings = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: app.hasGeminiAPIKey ? "key.fill" : "key")
                    Text(l10n.geminiKeyButton)
                }
                .font(.system(size: 10, weight: .medium))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.1), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Category Switcher

    private var categoryTabsRow: some View {
        HStack(spacing: 6) {
            ForEach(TemplateCategory.allCases) { category in
                let isSelected = app.selectedTemplateCategory == category
                let count = ImageMotionTemplate.templates(for: category).count
                Button {
                    app.selectTemplateCategory(category)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: category.iconName)
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(category.displayName)
                            .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        Text("\(count)")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(isSelected ? Color.accentColor.opacity(0.25) : Color.white.opacity(0.08))
                            .clipShape(Capsule())
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(isSelected ? Color.accentColor.opacity(0.20) : Color.white.opacity(0.05))
                    .foregroundColor(isSelected ? .primary : .secondary)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule().stroke(
                            isSelected ? Color.accentColor.opacity(0.55) : Color.white.opacity(0.08),
                            lineWidth: isSelected ? 1.0 : 0.5
                        )
                    )
                }
                .buttonStyle(.plain)
                .disabled(app.processor.isProcessing)
            }
            Spacer()
        }
    }

    // MARK: - Empty Category Placeholder (Mirror Selfie)

    private var emptyCategoryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "person.crop.rectangle.stack")
                    .font(.system(size: 18))
                    .foregroundColor(.accentColor)
                Text(l10n.mirrorSelfieComingTitle)
                    .font(.system(size: 12.5, weight: .semibold))
            }
            Text(l10n.mirrorSelfieComingDesc)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(l10n.switchToFoodCategory) {
                app.selectTemplateCategory(.food)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.white.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [5]))
                )
        )
    }

    // MARK: - Template Cards

    private var templateGrid: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(activeTemplates) { tpl in
                templateCard(tpl)
            }
        }
    }

    private func templateCard(_ template: ImageMotionTemplate) -> some View {
        let selected = app.selectedTemplate == template
        return Button {
            app.selectImageTemplate(template)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: template.iconName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(selected ? .accentColor : .secondary)
                    Spacer(minLength: 2)
                    if template.isAIRecommended {
                        Text(l10n.aiTag)
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Color.purple.opacity(0.2))
                            .foregroundColor(.purple)
                            .clipShape(Capsule())
                    }
                }
                Text(template.displayName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text(template.shortDescription)
                    .font(.system(size: 9.5))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .topLeading)
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? Color.accentColor.opacity(0.18) : Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? Color.accentColor.opacity(0.6) : Color.white.opacity(0.08),
                            lineWidth: selected ? 1.2 : 0.6)
            )
        }
        .buttonStyle(.plain)
        .disabled(app.processor.isProcessing)
    }

    // MARK: - Duration Slider

    private var durationRow: some View {
        HStack(spacing: 10) {
            Text(l10n.templateDurationLabel)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
            Slider(value: $app.imageDuration, in: 1.5...3.0, step: 0.1) { editing in
                if !editing {
                    app.onImageTemplateParameterChanged()
                }
            }
            Text(String(format: "%.1fs", app.imageDuration))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .frame(width: 36, alignment: .trailing)
        }
    }

    // MARK: - AI Toggle & Preview

    private var aiEngineRow: some View {
        HStack(spacing: 10) {
            Toggle(isOn: Binding(
                get: { app.useGeminiAIForTemplates },
                set: { newVal in
                    if newVal && !app.hasGeminiAPIKey {
                        app.showGeminiSettings = true
                    } else {
                        app.useGeminiAIForTemplates = newVal
                    }
                }
            )) {
                Label(l10n.useGeminiAIToggle, systemImage: "wand.and.stars.inverse")
                    .font(.system(size: 11))
            }
            .toggleStyle(.checkbox)

            Text(app.hasGeminiAPIKey ? l10n.geminiKeyConfigured : l10n.geminiKeyMissing)
                .font(.system(size: 10))
                .foregroundColor(app.hasGeminiAPIKey ? .green : .secondary)

            Spacer()

            if app.useGeminiAIForTemplates && app.hasGeminiAPIKey {
                Button(action: app.generateAITemplatePreview) {
                    Label(
                        app.hasCachedAIClip(for: app.selectedTemplate) ? l10n.aiPreviewReady : l10n.generateAIPreview,
                        systemImage: "sparkles.tv"
                    )
                    .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(app.isRenderingPreview || app.processor.isProcessing)
            }
        }
    }

    // MARK: - Batch Actions

    private var batchActionsRow: some View {
        let count = activeTemplates.count
        return HStack(spacing: 10) {
            Button(action: app.batchExportAllTemplates) {
                Label(l10n.batchExportAll(count: count), systemImage: "square.stack.3d.up.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 24)
            }
            .buttonStyle(.borderedProminent)
            .tint(.accentColor)
            .disabled(app.processor.isProcessing || count == 0)

            Button(action: app.batchSaveAllTemplatesToPhotos) {
                Label(l10n.batchSaveAllPhotos(count: count), systemImage: "photo.stack")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 24)
            }
            .buttonStyle(.bordered)
            .disabled(app.processor.isProcessing || count == 0)
        }
    }

    // MARK: - Gemini Settings Sheet

    private var geminiSettingsSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(l10n.geminiSettingsTitle, systemImage: "key.fill")
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Button("OK") { app.showGeminiSettings = false }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            Text(l10n.geminiSettingsHint)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SecureField(l10n.geminiKeyPlaceholder, text: $app.geminiAPIKey)
                .textFieldStyle(.roundedBorder)
            HStack {
                Text(app.hasGeminiAPIKey ? l10n.geminiKeyConfigured : l10n.geminiKeyMissing)
                    .font(.system(size: 11))
                    .foregroundColor(app.hasGeminiAPIKey ? .green : .secondary)
                Spacer()
                if !app.geminiAPIKey.isEmpty {
                    Button(l10n.resetGrade) { app.geminiAPIKey = "" }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                }
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
