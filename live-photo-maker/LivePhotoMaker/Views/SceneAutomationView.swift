import SwiftUI
import AVKit
import AppKit
import UniformTypeIdentifiers

struct SceneAutomationView: View {
    @ObservedObject var app: AppState
    @EnvironmentObject var l10n: L10n

    private let templateColumns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            leftConfigColumn
                .frame(minWidth: 430, maxWidth: 500, maxHeight: .infinity)
            Divider().opacity(0.2)
            rightPreviewColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(isPresented: $app.showTemplateEditorSheet) {
            TemplateEditorSheet(app: app)
        }
        .sheet(isPresented: $app.showAddCategorySheet) {
            addCategorySheet
        }
        .sheet(isPresented: $app.showGeminiSettings) {
            geminiKeySheet
        }
    }

    // MARK: - Left Configuration Column

    private var leftConfigColumn: some View {
        ScrollView {
            VStack(spacing: 14) {
                sourceSelectionCard
                if app.sourceUseAI {
                    sceneTemplatesCard
                    recipeAndPromptCard
                }
                if app.sourceUseLocalPhotos {
                    myPhotosCard
                }
                liveOutputConfigCard
            }
            .padding(16)
        }
    }

    // 1. Multi-select Image Sources
    private var sourceSelectionCard: some View {
        GlassCard(cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Label(l10n.sourceSelectionTitle, systemImage: "checklist")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button {
                        app.templateStore.pickTemplatesRootFolder()
                    } label: {
                        Label(l10n.selectTemplatesDir, systemImage: "folder")
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(app.templateStore.templatesRootURL.path)

                    Button {
                        app.showGeminiSettings = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: app.hasGeminiAPIKey ? "key.fill" : "key")
                            Text(l10n.geminiKeyButton)
                        }
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 16) {
                    Toggle(isOn: Binding(
                        get: { app.sourceUseAI },
                        set: { app.toggleSourceAI($0) }
                    )) {
                        Label(l10n.sourceUseAIToggle, systemImage: "sparkles")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .toggleStyle(.checkbox)

                    Toggle(isOn: Binding(
                        get: { app.sourceUseLocalPhotos },
                        set: { app.toggleSourceLocalPhotos($0) }
                    )) {
                        Label(l10n.sourceUseLocalToggle, systemImage: "photo.on.rectangle")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .toggleStyle(.checkbox)

                    Spacer()

                    let plannedCount = (app.sourceUseAI ? app.aiGenerateCount : 0)
                        + (app.sourceUseLocalPhotos ? app.userPhotoURLs.count : 0)
                    Text(l10n.t("预计 \(plannedCount) 张", "\(plannedCount) total"))
                        .font(.system(size: 10.5, weight: .bold))
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.16))
                        .foregroundColor(.accentColor)
                        .clipShape(Capsule())
                }

                if app.sourceUseAI && !app.hasGeminiAPIKey {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.circle.fill").foregroundColor(.orange)
                        Text(l10n.t("AI 生图需要先在右上角填入 GEMINI_API_KEY（纯用「自己的图片」时无需 Key）", "AI generation requires GEMINI_API_KEY (My Photos works free offline)."))
                            .font(.system(size: 10.5))
                            .foregroundColor(.orange)
                    }
                }
            }
            .padding(12)
        }
    }

    // 2. Scene Templates Library
    private var sceneTemplatesCard: some View {
        GlassCard(cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(l10n.sceneTemplatesTitle, systemImage: "rectangle.stack.badge.plus")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button {
                        app.openCreateTemplateSheet(from: nil)
                    } label: {
                        Label(l10n.newTemplateFromPhoto, systemImage: "plus.circle.fill")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                // Category chips + add category
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(app.templateStore.categories) { cat in
                            let selected = app.selectedSceneCategoryId == cat.id
                            let count = app.templateStore.templates(in: cat.id).count
                            Button {
                                app.selectSceneCategory(cat.id)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: cat.iconName).font(.system(size: 10))
                                    Text(cat.displayName).font(.system(size: 11, weight: selected ? .semibold : .regular))
                                    Text("\(count)")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(selected ? Color.accentColor.opacity(0.25) : Color.white.opacity(0.08))
                                        .clipShape(Capsule())
                                }
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .background(selected ? Color.accentColor.opacity(0.2) : Color.white.opacity(0.05))
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(selected ? Color.accentColor.opacity(0.5) : .white.opacity(0.08), lineWidth: 0.7))
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            app.showAddCategorySheet = true
                        } label: {
                            Label(l10n.newCategoryButton, systemImage: "plus")
                                .font(.system(size: 10.5))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Color.white.opacity(0.05))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Templates Grid
                let templates = app.currentSceneCategoryTemplates
                if templates.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(l10n.t("该分类暂无模板，可上传一张实拍参考图立即创建。", "No templates in this category yet. Create one from a photo."))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        Button(l10n.newTemplateFromPhoto) {
                            app.openCreateTemplateSheet(from: nil)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.04)))
                } else {
                    LazyVGrid(columns: templateColumns, spacing: 8) {
                        ForEach(templates) { tpl in
                            sceneTemplateCard(tpl)
                        }
                    }
                }
            }
            .padding(12)
        }
    }

    private func sceneTemplateCard(_ tpl: SceneTemplate) -> some View {
        let selected = app.selectedSceneTemplate?.id == tpl.id
        let thumbURL = app.templateStore.primaryReferenceImageURL(for: tpl)
        return Button {
            app.selectSceneTemplate(tpl)
        } label: {
            HStack(spacing: 8) {
                Group {
                    if let u = thumbURL, let img = NSImage(contentsOf: u) {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.white.opacity(0.08)
                            .overlay(Image(systemName: "photo").foregroundColor(.secondary))
                    }
                }
                .frame(width: 44, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 6))

                VStack(alignment: .leading, spacing: 3) {
                    Text(tpl.name)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if !tpl.sceneTag.isEmpty {
                            Text(tpl.sceneTag)
                                .font(.system(size: 9, weight: .medium))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.18))
                                .foregroundColor(.accentColor)
                                .clipShape(Capsule())
                        }
                        if tpl.allowMultiContainer {
                            Text("\(tpl.minContainers)–\(tpl.maxContainers)碗")
                                .font(.system(size: 8.5))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Color.orange.opacity(0.16))
                                .foregroundColor(.orange)
                                .clipShape(Capsule())
                        }
                    }
                    Text(tpl.preferredMotion.displayName)
                        .font(.system(size: 9.5))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? Color.accentColor.opacity(0.18) : Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? Color.accentColor.opacity(0.65) : Color.white.opacity(0.08),
                            lineWidth: selected ? 1.2 : 0.6)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                app.openEditTemplateSheet(for: tpl)
            } label: {
                Label(l10n.t("编辑模板规则", "Edit Template"), systemImage: "pencil")
            }
            Button(role: .destructive) {
                app.deleteSceneTemplate(tpl)
            } label: {
                Label(l10n.t("删除模板", "Delete Template"), systemImage: "trash")
            }
        }
    }

    // 3. Recipe Pool & Custom Dish Prompt
    private var recipeAndPromptCard: some View {
        GlassCard(cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(l10n.recipePoolTitle, systemImage: "wand.and.stars")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button {
                        app.pickRandomRecipes()
                    } label: {
                        Label(l10n.randomRecipesButton, systemImage: "dice")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                // Quick matching recipe chips
                let matchingTag = app.selectedSceneTemplate?.sceneTag ?? ""
                let matchingIdeas = app.templateStore.recipes.filter {
                    matchingTag.isEmpty || $0.tags.contains(where: { $0.localizedCaseInsensitiveContains(matchingTag) })
                }
                let displayIdeas = matchingIdeas.isEmpty ? Array(app.templateStore.recipes.prefix(6)) : matchingIdeas
                if !displayIdeas.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(displayIdeas.prefix(8)) { idea in
                                let picked = app.pickedRecipes.contains(where: { $0.id == idea.id })
                                Button {
                                    app.pickedRecipes = [idea]
                                    app.customDishPrompt = idea.promptText
                                } label: {
                                    Text(idea.title)
                                        .font(.system(size: 10.5))
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(picked ? Color.accentColor.opacity(0.22) : Color.white.opacity(0.06))
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                TextField(l10n.customDishPlaceholder, text: $app.customDishPrompt, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
                    .font(.system(size: 11.5))

                if app.pickedRecipes.count > 1 {
                    Text(l10n.t("已随机抽取 \(app.pickedRecipes.count) 组：", "Picked \(app.pickedRecipes.count) ideas: ")
                         + app.pickedRecipes.map(\.title).joined(separator: " / "))
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 8) {
                    Text(l10n.aiCountLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                    ForEach(1...4, id: \.self) { n in
                        Button {
                            app.aiGenerateCount = n
                        } label: {
                            Text("\(n)")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 28, height: 22)
                                .background(app.aiGenerateCount == n ? Color.accentColor.opacity(0.22) : Color.white.opacity(0.06))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
            }
            .padding(12)
        }
    }

    // 4. My Own Photos Multi-select Card
    private var myPhotosCard: some View {
        GlassCard(cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(l10n.myPhotosPoolTitle, systemImage: "photo.stack")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if !app.userPhotoURLs.isEmpty {
                        Button(l10n.clearMyPhotosButton) {
                            app.clearUserPhotos()
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                    }
                    Button {
                        app.addUserPhotosFromDialog()
                    } label: {
                        Label(l10n.addMyPhotosButton, systemImage: "plus.circle.fill")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if app.userPhotoURLs.isEmpty {
                    Button {
                        app.addUserPhotosFromDialog()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "photo.badge.plus")
                            Text(l10n.t("点击选择多张图片，或直接把自己的照片拖入窗口", "Click to select photos or drag & drop images here"))
                                .font(.system(size: 11))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [5])))
                    }
                    .buttonStyle(.plain)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(app.userPhotoURLs.enumerated()), id: \.element) { idx, url in
                                VStack(spacing: 4) {
                                    ZStack(alignment: .topTrailing) {
                                        if let img = NSImage(contentsOf: url) {
                                            Image(nsImage: img)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 68, height: 88)
                                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                        }
                                        Button {
                                            app.removeUserPhoto(at: idx)
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.system(size: 13))
                                                .foregroundColor(.white)
                                                .background(Circle().fill(Color.black.opacity(0.6)))
                                        }
                                        .buttonStyle(.plain)
                                        .padding(3)
                                    }
                                    Button {
                                        app.openCreateTemplateSheet(from: url)
                                    } label: {
                                        Text(l10n.saveAsTemplateShort)
                                            .font(.system(size: 9.5, weight: .medium))
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.18))
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .padding(12)
        }
    }

    // 5. Live Motion & Export Options
    private var liveOutputConfigCard: some View {
        GlassCard(cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(l10n.motionStrategyLabel)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.secondary)
                    Picker("", selection: $app.motionStrategy) {
                        ForEach(MotionAssignmentStrategy.allCases) { strategy in
                            Text(strategy.displayName).tag(strategy)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 190)

                    Spacer()
                    Text("🍠 小红书 · 720p")
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.pink.opacity(0.15))
                        .foregroundColor(.pink)
                        .clipShape(Capsule())
                }

                HStack(spacing: 10) {
                    Text(l10n.templateDurationLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                    Slider(value: $app.automationDuration, in: 1.5...2.8, step: 0.1)
                    Text(String(format: "%.1fs", app.automationDuration))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .frame(width: 36, alignment: .trailing)
                }

                Toggle(isOn: $app.reviewBeforeLiveConversion) {
                    Text(l10n.reviewBeforeLiveLabel)
                        .font(.system(size: 11.5))
                }
                .toggleStyle(.checkbox)

                Toggle(isOn: Binding(
                    get: { app.automationUseGeminiVideo },
                    set: { on in
                        if on && !app.hasGeminiAPIKey {
                            app.showGeminiSettings = true
                        } else {
                            app.automationUseGeminiVideo = on
                        }
                    }
                )) {
                    Label(l10n.useGeminiAIToggle, systemImage: "sparkles.tv")
                        .font(.system(size: 11.5))
                }
                .toggleStyle(.checkbox)
            }
            .padding(12)
        }
    }

    // MARK: - Right Preview & Action Column

    private var rightPreviewColumn: some View {
        VStack(spacing: 0) {
            previewContentArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(16)

            Divider().opacity(0.12)

            bottomAutomationActionBar
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial)
        }
    }

    @ViewBuilder
    private var previewContentArea: some View {
        if let candidate = app.selectedAutomationCandidate {
            VStack(spacing: 12) {
                GlassCard(cornerRadius: 16) {
                    VStack(spacing: 10) {
                        HStack {
                            Text(candidate.source.badgeText)
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background((candidate.source.isAI ? Color.purple : Color.blue).opacity(0.2))
                                .foregroundColor(candidate.source.isAI ? .purple : .blue)
                                .clipShape(Capsule())
                            Text(candidate.displayTitle)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                            Spacer()

                            Menu {
                                ForEach(ImageMotionTemplate.allCases) { tpl in
                                    Button(tpl.displayName) {
                                        app.updateCandidateMotion(id: candidate.id, to: tpl)
                                    }
                                }
                            } label: {
                                Label(candidate.motionTemplate.displayName, systemImage: candidate.motionTemplate.iconName)
                                    .font(.system(size: 11))
                            }
                            .controlSize(.small)

                            Button {
                                app.previewCandidateLive(candidate)
                            } label: {
                                Label(l10n.previewLiveButton, systemImage: "play.fill")
                                    .font(.system(size: 11))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(app.isRenderingAutomationPreview)

                            if candidate.source.isAI {
                                Button {
                                    app.rerollAICandidate(id: candidate.id)
                                } label: {
                                    Label(l10n.rerollImageButton, systemImage: "arrow.clockwise")
                                        .font(.system(size: 11))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(app.processor.isProcessing)
                            }
                        }

                        if let player = app.automationPreviewPlayer {
                            VideoPlayerView(player: player)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        } else if let img = NSImage(contentsOf: candidate.imageURL) {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding(10)
                }

                // Candidate thumbnail strip
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(app.automationCandidates) { item in
                            let selected = item.id == candidate.id
                            ZStack(alignment: .topTrailing) {
                                Button {
                                    app.stopAutomationPreview()
                                    app.selectedCandidateId = item.id
                                } label: {
                                    VStack(spacing: 4) {
                                        if let img = NSImage(contentsOf: item.imageURL) {
                                            Image(nsImage: img)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 64, height: 84)
                                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                        }
                                        HStack(spacing: 3) {
                                            Text(item.source.badgeText)
                                                .font(.system(size: 8.5, weight: .bold))
                                                .foregroundColor(item.source.isAI ? .purple : .blue)
                                            if case .completed = item.state {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.system(size: 9))
                                                    .foregroundColor(.green)
                                            }
                                        }
                                    }
                                    .padding(4)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Color.accentColor.opacity(0.22) : Color.white.opacity(0.05)))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? Color.accentColor : .clear, lineWidth: 1.5))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    app.removeCandidate(id: item.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundColor(.white)
                                        .background(Circle().fill(Color.black.opacity(0.6)))
                                }
                                .buttonStyle(.plain)
                                .padding(4)
                            }
                        }
                    }
                }
                .frame(height: 110)
            }
        } else if app.sourceUseAI, let tpl = app.selectedSceneTemplate {
            GlassCard(cornerRadius: 16) {
                VStack(spacing: 12) {
                    HStack {
                        Label(l10n.t("当前参考底图：\(tpl.name)", "Template Reference: \(tpl.name)"), systemImage: "photo")
                            .font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        Button(l10n.t("编辑规则", "Edit Rules")) {
                            app.openEditTemplateSheet(for: tpl)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    if let refURL = app.templateStore.primaryReferenceImageURL(for: tpl),
                       let img = NSImage(contentsOf: refURL) {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("🔒 固定：\(tpl.lockedElements)")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                        Text("✨ 可变：\(tpl.variableRules)")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(12)
            }
        } else {
            GlassCard(cornerRadius: 16) {
                VStack(spacing: 12) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.system(size: 40))
                        .foregroundColor(.secondary)
                    Text(l10n.t("请在左侧勾选图片来源并选择模板或添加自己的图片", "Select image sources on the left to begin"))
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var hasPendingReviewCandidates: Bool {
        !app.automationCandidates.isEmpty && app.automationCandidates.contains {
            if case .completed = $0.state { return false }
            return true
        }
    }

    private var bottomAutomationActionBar: some View {
        HStack(spacing: 12) {
            if app.processor.isProcessing {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: app.processor.progress)
                        .progressViewStyle(.linear)
                        .frame(width: 170)
                    Text(app.processor.statusMessage)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            } else if !app.processor.statusMessage.isEmpty {
                Text(app.processor.statusMessage)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if app.reviewBeforeLiveConversion && hasPendingReviewCandidates {
                Button {
                    app.runAutomationPipeline(saveToPhotos: false)
                } label: {
                    Text(l10n.t("重新抽取", "Regenerate"))
                }
                .buttonStyle(.bordered)
                .disabled(app.processor.isProcessing)

                Button {
                    app.convertReviewedCandidatesToLive(saveToPhotos: false)
                } label: {
                    Label(l10n.confirmConvertExport, systemImage: "livephoto")
                }
                .buttonStyle(.borderedProminent)
                .disabled(app.processor.isProcessing)

                Button {
                    app.convertReviewedCandidatesToLive(saveToPhotos: true)
                } label: {
                    Label(l10n.confirmConvertPhotos, systemImage: "photo.on.rectangle.angled")
                }
                .buttonStyle(.bordered)
                .disabled(app.processor.isProcessing)
            } else {
                Button {
                    app.runAutomationPipeline(saveToPhotos: false)
                } label: {
                    Label(l10n.runAutomationExport, systemImage: "wand.and.stars")
                        .frame(minWidth: 150, minHeight: 26)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(app.processor.isProcessing)

                Button {
                    app.runAutomationPipeline(saveToPhotos: true)
                } label: {
                    Label(l10n.runAutomationPhotos, systemImage: "photo.on.rectangle.angled")
                        .frame(minWidth: 150, minHeight: 26)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(app.processor.isProcessing)
            }
        }
    }

    // MARK: - Sheets

    private var addCategorySheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(l10n.newCategoryButton)
                .font(.system(size: 15, weight: .bold))
            TextField(l10n.t("输入分类名称（如：对镜自拍 / 桌面好物）", "Category name (e.g. Mirror Selfie)"), text: $app.newCategoryNameInput)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(l10n.t("取消", "Cancel")) { app.showAddCategorySheet = false }
                    .buttonStyle(.bordered)
                Button(l10n.save) { app.commitNewCategory() }
                    .buttonStyle(.borderedProminent)
                    .disabled(app.newCategoryNameInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private var geminiKeySheet: some View {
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

// MARK: - Template Create / Edit Sheet

struct TemplateEditorSheet: View {
    @ObservedObject var app: AppState
    @EnvironmentObject var l10n: L10n
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var categoryId: String = "dining"
    @State private var sceneTag: String = ""
    @State private var lockedElements: String = ""
    @State private var variableRules: String = ""
    @State private var containerRule: String = ""
    @State private var allowMultiContainer: Bool = false
    @State private var minContainers: Int = 1
    @State private var maxContainers: Int = 2
    @State private var preferredMotion: ImageMotionTemplate = .handheldLive
    @State private var pickedImageURL: URL? = nil
    @State private var isAnalyzing = false
    @State private var localError: String = ""

    var isEditing: Bool { app.editingSceneTemplate != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(isEditing ? l10n.templateEditorTitleEdit : l10n.templateEditorTitleNew)
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button(l10n.t("关闭", "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            HStack(alignment: .top, spacing: 14) {
                // Image picker + AI auto-analyze
                VStack(spacing: 8) {
                    Group {
                        if let u = pickedImageURL, let img = NSImage(contentsOf: u) {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Color.white.opacity(0.06)
                                .overlay(
                                    VStack(spacing: 6) {
                                        Image(systemName: "photo.badge.plus").font(.system(size: 24))
                                        Text(l10n.t("选择参考照片", "Pick Photo")).font(.system(size: 11))
                                    }
                                    .foregroundColor(.secondary)
                                )
                        }
                    }
                    .frame(width: 140, height: 185)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .onTapGesture { pickReferencePhoto() }

                    Button(l10n.t("更换参考图", "Pick Photo")) { pickReferencePhoto() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                    Button {
                        runAIAnalyze()
                    } label: {
                        HStack(spacing: 4) {
                            if isAnalyzing { ProgressView().controlSize(.mini) }
                            Text(l10n.aiAnalyzePhotoButton)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(pickedImageURL == nil || isAnalyzing)
                }

                // Form fields
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(l10n.t("模板名称", "Name")).font(.system(size: 11, weight: .medium))
                                TextField("如：食堂黑盘套餐", text: $name).textFieldStyle(.roundedBorder)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(l10n.t("场景标签", "Tag")).font(.system(size: 11, weight: .medium))
                                TextField("如：食堂 / 居家 / 自拍", text: $sceneTag).textFieldStyle(.roundedBorder)
                                    .frame(width: 130)
                            }
                        }

                        HStack(spacing: 12) {
                            Picker(l10n.t("所属分类", "Category"), selection: $categoryId) {
                                ForEach(app.templateStore.categories) { cat in
                                    Text(cat.displayName).tag(cat.id)
                                }
                            }
                            Picker(l10n.t("默认动效", "Motion"), selection: $preferredMotion) {
                                ForEach(ImageMotionTemplate.allCases) { tpl in
                                    Text(tpl.displayName).tag(tpl)
                                }
                            }
                        }
                        .font(.system(size: 11.5))

                        Toggle(l10n.t("容器数量允许浮动（如 1–2 个碗/锅）", "Allow variable container count (e.g. 1–2 bowls)"), isOn: $allowMultiContainer)
                            .font(.system(size: 11.5))

                        if allowMultiContainer {
                            HStack(spacing: 10) {
                                Stepper("Min: \(minContainers)", value: $minContainers, in: 1...4)
                                Stepper("Max: \(maxContainers)", value: $maxContainers, in: minContainers...5)
                            }
                            .font(.system(size: 11))
                        }

                        Text(l10n.t("固定不变元素（背景/桌面/托盘/光线）", "Locked Elements (Background / Table / Lighting)")).font(.system(size: 11, weight: .medium))
                        TextField("Keep the table, tray, background, lighting...", text: $lockedElements, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(2...4)

                        Text(l10n.t("可变内容规则（菜式/摆盘/筷子位置/穿搭）", "Variable Rules (Dishes / Layout / Outfit)")).font(.system(size: 11, weight: .medium))
                        TextField("Replace dishes inside bowls; minor chopstick angle variation allowed...", text: $variableRules, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(2...4)

                        Text(l10n.t("容器数量与位置说明", "Container Rule")).font(.system(size: 11, weight: .medium))
                        TextField("e.g. 1 to 2 bowls/pots naturally arranged", text: $containerRule, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(1...3)
                    }
                }
            }

            if !localError.isEmpty {
                Text(localError)
                    .font(.system(size: 11))
                    .foregroundColor(.red)
            }

            HStack {
                Spacer()
                Button(l10n.t("保存模板到仓库", "Save Template")) {
                    saveTemplate()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || pickedImageURL == nil)
            }
        }
        .padding(20)
        .frame(width: 660, height: 470)
        .onAppear { populateInitialState() }
    }

    private func populateInitialState() {
        if let existing = app.editingSceneTemplate {
            name = existing.name
            categoryId = existing.categoryId
            sceneTag = existing.sceneTag
            lockedElements = existing.lockedElements
            variableRules = existing.variableRules
            containerRule = existing.containerRule
            allowMultiContainer = existing.allowMultiContainer
            minContainers = existing.minContainers
            maxContainers = existing.maxContainers
            preferredMotion = existing.preferredMotion
            pickedImageURL = app.templateStore.primaryReferenceImageURL(for: existing)
        } else {
            categoryId = app.selectedSceneCategoryId
            pickedImageURL = app.templateDraftImageURL
            if pickedImageURL != nil && app.hasGeminiAPIKey && name.isEmpty {
                runAIAnalyze()
            }
        }
    }

    private func pickReferencePhoto() {
        let panel = NSOpenPanel()
        var types: [UTType] = [.image, .jpeg, .png, .heic]
        if let webp = UTType(filenameExtension: "webp") { types.append(webp) }
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            pickedImageURL = url
        }
    }

    private func runAIAnalyze() {
        guard let url = pickedImageURL else { return }
        guard app.hasGeminiAPIKey else {
            localError = l10n.t("未配置 GEMINI_API_KEY，可先手动填写规则保存，或去设置填入 Key 自动分析。", "No GEMINI_API_KEY configured; fill rules manually or set your key.")
            return
        }
        localError = ""
        isAnalyzing = true
        let catName = app.templateStore.categories.first(where: { $0.id == categoryId })?.nameZh ?? categoryId
        Task {
            do {
                let draft = try await GeminiImageService.analyzePhotoToTemplateDraft(
                    imageURL: url,
                    categoryHint: catName,
                    apiKey: app.effectiveGeminiAPIKey
                )
                name = draft.suggestedName
                sceneTag = draft.sceneTag
                lockedElements = draft.lockedElements
                variableRules = draft.variableRules
                containerRule = draft.containerRule
                allowMultiContainer = draft.allowMultiContainer
                minContainers = max(1, draft.minContainers)
                maxContainers = max(minContainers, draft.maxContainers)
                preferredMotion = ImageMotionTemplate(rawValue: draft.preferredMotionTemplate) ?? .handheldLive
                isAnalyzing = false
            } catch {
                localError = error.localizedDescription
                isAnalyzing = false
            }
        }
    }

    private func saveTemplate() {
        guard let imgURL = pickedImageURL else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let ratio = GeminiImageService.inferAspectRatioString(from: imgURL)

        let formatter = ISO8601DateFormatter()
        let templateId: String
        if let existing = app.editingSceneTemplate {
            templateId = existing.id
        } else {
            let safeSlug = trimmedName.lowercased()
                .replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
            let prefix = safeSlug.isEmpty ? "tpl" : safeSlug
            templateId = "\(prefix)_\(Int(Date().timeIntervalSince1970) % 100000)"
        }

        let finalLocked = lockedElements.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Keep the overall background, table/mirror environment, natural lighting, and smartphone camera perspective consistent."
            : lockedElements
        let finalVariable = variableRules.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Replace the main subject/dishes naturally while allowing subtle natural placement variation."
            : variableRules
        let finalContainer = containerRule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (allowMultiContainer ? "Allow \(minContainers) to \(maxContainers) containers naturally." : "Keep the container layout natural and realistic.")
            : containerRule

        let tpl = SceneTemplate(
            id: templateId,
            name: trimmedName,
            categoryId: categoryId,
            sceneTag: sceneTag.trimmingCharacters(in: .whitespacesAndNewlines),
            referenceImages: app.editingSceneTemplate?.referenceImages ?? ["reference.jpg"],
            lockedElements: finalLocked,
            variableRules: finalVariable,
            containerRule: finalContainer,
            preferredMotionTemplate: preferredMotion.rawValue,
            aspectRatio: ratio,
            allowMultiContainer: allowMultiContainer,
            minContainers: minContainers,
            maxContainers: max(minContainers, maxContainers),
            createdAt: app.editingSceneTemplate?.createdAt ?? formatter.string(from: Date())
        )

        do {
            let saved: SceneTemplate
            if let existing = app.editingSceneTemplate {
                if imgURL != app.templateStore.primaryReferenceImageURL(for: existing) {
                    saved = try app.templateStore.saveNewTemplate(tpl, sourceImageURLs: [imgURL])
                } else {
                    try app.templateStore.updateTemplate(tpl, previousCategoryId: existing.categoryId)
                    saved = tpl
                }
            } else {
                saved = try app.templateStore.saveNewTemplate(tpl, sourceImageURLs: [imgURL])
            }
            app.selectSceneTemplate(saved)
            dismiss()
        } catch {
            localError = error.localizedDescription
        }
    }
}
