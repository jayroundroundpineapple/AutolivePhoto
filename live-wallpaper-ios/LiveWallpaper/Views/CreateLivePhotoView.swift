import PhotosUI
import SwiftUI
import UIKit

/// 「用自己的照片做壁纸」：选图 → 选镜头动效 → 本机生成实况照片（jpg + mov）→ 回到主页预览并保存。
struct CreateLivePhotoView: View {
    let onGenerated: (WallpaperPack) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var pickerItem: PhotosPickerItem?
    @State private var previewImage: UIImage?
    @State private var sourceURL: URL?
    @State private var selectedTemplate: ImageMotionTemplate = .handheldLive
    @State private var isLoadingPhoto = false
    @State private var isGenerating = false
    @State private var progress: Double = 0
    @State private var errorInfo: CreateErrorInfo?
    @State private var generationTask: Task<Void, Never>?
    #if DEBUG
    @State private var didAutoRun = false
    #endif

    private let gridColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    private let darkInk = Color(red: 0.11, green: 0.08, blue: 0.03)

    var body: some View {
        ZStack {
            sheetBackground

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    photoSection
                    templateSection
                    footnote
                }
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 26)
            }
        }
        .safeAreaInset(edge: .bottom) {
            bottomBar
        }
        .interactiveDismissDisabled(isGenerating)
        .onChange(of: pickerItem) { _, item in
            loadPickedPhoto(item)
        }
        .alert(item: $errorInfo) { info in
            Alert(
                title: Text(info.title),
                message: Text(info.message),
                dismissButton: .default(Text("知道了"))
            )
        }
        .onDisappear {
            generationTask?.cancel()
        }
        #if DEBUG
        .task {
            await runDebugAutoGenerateIfNeeded()
        }
        #endif
    }

    // MARK: - Background & header

    private var sheetBackground: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.065, blue: 0.12),
                    Color(red: 0.028, green: 0.032, blue: 0.06)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            RadialGradient(
                colors: [Theme.accent.opacity(0.11), .clear],
                center: .top,
                startRadius: 10,
                endRadius: 380
            )
            .ignoresSafeArea()
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("用自己的照片做壁纸")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("选一张照片和镜头动效，几秒生成锁屏实况")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
            }

            Spacer(minLength: 0)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.82))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(0.09)))
                    .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .disabled(isGenerating)
            .opacity(isGenerating ? 0.35 : 1)
            .accessibilityLabel("关闭")
        }
        .padding(.top, 4)
    }

    // MARK: - Step 1: photo

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("1", "选择照片")

            if let previewImage {
                selectedPhotoCard(previewImage)
            } else {
                emptyPhotoPicker
            }
        }
    }

    private var emptyPhotoPicker: some View {
        PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
            VStack(spacing: 10) {
                if isLoadingPhoto {
                    ProgressView()
                        .tint(Theme.accent)
                    Text("正在读取照片…")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                } else {
                    ZStack {
                        Circle()
                            .fill(Theme.accent.opacity(0.14))
                            .frame(width: 54, height: 54)
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    Text("从相册选择一张照片")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("建议使用竖图 · 支持 JPG / PNG / HEIC\n系统选图器只把选中的这一张交给 App")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 172)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Theme.accent.opacity(0.38), style: StrokeStyle(lineWidth: 1.2, dash: [7, 6]))
            )
        }
        .buttonStyle(.plain)
        .disabled(isGenerating)
        .opacity(isGenerating ? 0.5 : 1)
        .accessibilityLabel("从相册选择一张照片")
    }

    private func selectedPhotoCard(_ image: UIImage) -> some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack(alignment: .top) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 104, height: 226)
                    .clipped()

                // 顶部灵动岛造型，预览锁屏裁切后的观感
                Capsule()
                    .fill(Color.black.opacity(0.9))
                    .frame(width: 38, height: 11)
                    .padding(.top, 8)
            }
            .frame(width: 104, height: 226)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.4), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.2
                    )
            )
            .shadow(color: Color.black.opacity(0.5), radius: 14, x: 0, y: 10)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.success)
                    Text("照片已就绪")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .padding(.top, 4)

                Text("将按锁屏比例 9:19.5 居中裁切\n输出 1080 × 2340 实况壁纸")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryText)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)

                PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                    HStack(spacing: 6) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 12, weight: .semibold))
                        Text("更换照片")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Theme.accent.opacity(0.13)))
                    .overlay(Capsule().stroke(Theme.accent.opacity(0.32), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .disabled(isGenerating || isLoadingPhoto)

                if isLoadingPhoto {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Theme.accent)
                        Text("正在读取照片…")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 0.8)
        )
    }

    // MARK: - Step 2: motion template

    private var templateSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("2", "选择镜头动效")

            LazyVGrid(columns: gridColumns, spacing: 10) {
                ForEach(ImageMotionTemplate.allCases) { template in
                    templateCard(template)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "clock")
                    .font(.system(size: 10.5, weight: .semibold))
                Text("成片固定 3 秒 · 30 fps · 1080 × 2340 · 无音轨")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(Theme.tertiaryText)
            .padding(.top, 1)
        }
    }

    private func templateCard(_ template: ImageMotionTemplate) -> some View {
        let isSelected = selectedTemplate == template

        return Button {
            guard !isGenerating else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                selectedTemplate = template
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(isSelected ? Theme.accent : Theme.accent.opacity(0.13))
                            .frame(width: 30, height: 30)
                        Image(systemName: template.iconName)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(isSelected ? darkInk : Theme.accent)
                    }

                    Spacer(minLength: 0)

                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isSelected ? Theme.accent : Color.white.opacity(0.18))
                }

                Text(template.displayName)
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                Text(template.shortDescription)
                    .font(.system(size: 11.5))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.78) : Theme.secondaryText)
                    .lineSpacing(2)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        isSelected
                            ? AnyShapeStyle(
                                LinearGradient(
                                    colors: [Theme.accent.opacity(0.25), Theme.accentDeep.opacity(0.10)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            : AnyShapeStyle(Theme.chipFill)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(
                        isSelected ? Theme.accent.opacity(0.78) : Theme.hairline,
                        lineWidth: isSelected ? 1.4 : 0.8
                    )
            )
            .shadow(
                color: isSelected ? Theme.accent.opacity(0.16) : .clear,
                radius: 14,
                x: 0,
                y: 6
            )
        }
        .buttonStyle(.plain)
        .disabled(isGenerating)
        .accessibilityLabel("\(template.displayName)，\(template.shortDescription)")
        .accessibilityAddTraits(isSelected ? AccessibilityTraits.isSelected : [])
    }

    // MARK: - Footnote & bottom bar

    private var footnote: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.tertiaryText)
                .padding(.top, 1)
            Text("生成全程在本机完成，不上传照片、不联网；保存时仅申请「添加照片」权限。")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.tertiaryText)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 2)
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if isGenerating {
                ProgressView(value: min(max(progress, 0), 1))
                    .progressViewStyle(.linear)
                    .tint(Theme.accent)
                    .scaleEffect(x: 1, y: 0.8, anchor: .center)
            }

            Button {
                generate()
            } label: {
                HStack(spacing: 9) {
                    if isGenerating {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(darkInk)
                            .scaleEffect(0.85)
                        Text("正在生成实况 \(Int((min(max(progress, 0), 1) * 100).rounded()))%")
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(size: 16, weight: .bold))
                        Text(canGenerate ? "生成实况壁纸" : (sourceURL == nil ? "先选择一张照片" : "正在读取照片…"))
                    }
                }
                .font(.system(size: 16.5, weight: .bold, design: .rounded))
                .foregroundStyle(darkInk)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(
                    LinearGradient(
                        colors: [Color(hex: 0xFFD995), Color(hex: 0xFFB45E), Color(hex: 0xFF9257)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: Capsule()
                )
                .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 0.8))
                .shadow(
                    color: Color(hex: 0xFF9A55).opacity(canGenerate || isGenerating ? 0.34 : 0.0),
                    radius: 18,
                    x: 0,
                    y: 8
                )
                .opacity(canGenerate || isGenerating ? 1 : 0.42)
            }
            .buttonStyle(.plain)
            .disabled(!canGenerate || isGenerating)
            .accessibilityLabel(isGenerating ? "正在生成实况壁纸" : "生成实况壁纸")
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(
            LinearGradient(
                stops: [
                    .init(color: Color(red: 0.028, green: 0.032, blue: 0.06).opacity(0), location: 0),
                    .init(color: Color(red: 0.028, green: 0.032, blue: 0.06).opacity(0.92), location: 0.38),
                    .init(color: Color(red: 0.028, green: 0.032, blue: 0.06), location: 0.62)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    private var canGenerate: Bool {
        sourceURL != nil && !isLoadingPhoto && !isGenerating
    }

    // MARK: - Actions

    private func sectionHeader(_ number: String, _ title: String) -> some View {
        HStack(spacing: 9) {
            Text(number)
                .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                .foregroundStyle(darkInk)
                .frame(width: 22, height: 22)
                .background(
                    Circle().fill(
                        LinearGradient(
                            colors: [Theme.accentBright, Theme.accent],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                )
            Text(title)
                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Spacer(minLength: 0)
        }
    }

    private func loadPickedPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        isLoadingPhoto = true

        Task {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw SourcePhotoError.unreadable
                }
                let prepared = try await Task.detached(priority: .userInitiated) {
                    try SourcePhotoPreparer.prepare(data: data)
                }.value

                await MainActor.run {
                    SourcePhotoPreparer.cleanup(sourceURL)
                    sourceURL = prepared.url
                    previewImage = prepared.image
                    isLoadingPhoto = false
                }
            } catch {
                await MainActor.run {
                    isLoadingPhoto = false
                    errorInfo = CreateErrorInfo(
                        title: "无法使用这张照片",
                        message: (error as? LocalizedError)?.errorDescription ?? "请换一张 JPG / PNG / HEIC 图片再试。"
                    )
                }
            }
        }
    }

    private func generate() {
        guard let sourceURL, canGenerate else { return }
        let template = selectedTemplate
        isGenerating = true
        progress = 0
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        generationTask = Task {
            do {
                let pack = try await LivePhotoStudio.generate(sourceURL: sourceURL, template: template) { value in
                    Task { @MainActor in
                        progress = value
                    }
                }
                SourcePhotoPreparer.cleanup(sourceURL)
                await MainActor.run {
                    isGenerating = false
                    progress = 1
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    onGenerated(pack)
                }
            } catch is CancellationError {
                await MainActor.run {
                    isGenerating = false
                }
            } catch {
                await MainActor.run {
                    isGenerating = false
                    errorInfo = CreateErrorInfo(
                        title: "生成失败",
                        message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    )
                }
            }
        }
    }

    #if DEBUG
    /// 调试专用：`-autogenerate` 时用包内样例图自动跑通 选图 → 生成 流程（Release 不包含）。
    private func runDebugAutoGenerateIfNeeded() async {
        guard ProcessInfo.processInfo.arguments.contains("-autogenerate"), !didAutoRun else { return }
        didAutoRun = true
        guard !isGenerating, sourceURL == nil,
              let bundled = Bundle.main.url(forResource: "Packs/000001/ios/000001", withExtension: "jpg"),
              let data = try? Data(contentsOf: bundled),
              let prepared = try? SourcePhotoPreparer.prepare(data: data) else { return }
        previewImage = prepared.image
        sourceURL = prepared.url
        selectedTemplate = .steaming
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-autotemplate"), args.indices.contains(idx + 1),
           let template = ImageMotionTemplate(rawValue: args[idx + 1]) {
            selectedTemplate = template
        }
        try? await Task.sleep(nanoseconds: 350_000_000)
        generate()
    }
    #endif
}

private struct CreateErrorInfo: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}
