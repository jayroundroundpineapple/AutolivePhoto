import SwiftUI
import UIKit

struct RootView: View {
    private let packs: [WallpaperPack]
    private let phoneSize = CGSize(width: 214, height: 463)

    @State private var selectedIndex = 0
    @State private var savingSku: String?
    @State private var savedSkus: Set<String> = []
    @State private var savedSheetPack: WallpaperPack?
    @State private var alertInfo: AlertInfo?
    #if DEBUG
    @State private var didAutoSave = false
    #endif

    init(packs: [WallpaperPack] = WallpaperLibrary.loadBundledPacks()) {
        self.packs = packs
    }

    private var selectedPack: WallpaperPack? {
        guard packs.indices.contains(selectedIndex) else { return nil }
        return packs[selectedIndex]
    }

    var body: some View {
        ZStack {
            if let pack = selectedPack {
                WallpaperBackdrop(image: pack.stillImage)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        header

                        if packs.count > 1 {
                            packSelector
                        }

                        previewCard(for: pack)
                        infoBlock(for: pack)
                        saveButton(for: pack)

                        if savedSkus.contains(pack.id) {
                            savedBanner()
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        SetupGuideView(highlighted: savedSkus.contains(pack.id))
                            .id("setupGuide")

                        privacyNote
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 40)
                }
                .scrollBounceBehavior(.basedOnSize)
                .animation(.spring(response: 0.45, dampingFraction: 0.86), value: savedSkus)
                #if DEBUG
                .onAppear {
                    guard ProcessInfo.processInfo.arguments.contains("-autosave"),
                          !didAutoSave,
                          let pack = selectedPack else { return }
                    didAutoSave = true
                    save(pack)
                }
                #endif
                .id(pack.id)
            } else {
                emptyState
            }
        }
        .preferredColorScheme(.dark)
        .sheet(item: $savedSheetPack) { pack in
            SavedGuideSheet(pack: pack)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
                .presentationBackground(Color(red: 0.028, green: 0.032, blue: 0.06))
        }
        .alert(item: $alertInfo) { info in
            if info.showSettings {
                return Alert(
                    title: Text(info.title),
                    message: Text(info.message),
                    primaryButton: .default(Text("去设置")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    },
                    secondaryButton: .cancel(Text("取消"))
                )
            }
            return Alert(
                title: Text(info.title),
                message: Text(info.message),
                dismissButton: .default(Text("知道了"))
            )
        }
    }

    // MARK: - Sections

    private var header: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Theme.accentBright, Theme.accent, Theme.accentDeep],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "livephoto")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color(red: 0.12, green: 0.085, blue: 0.03))
            }
            .frame(width: 40, height: 40)
            .shadow(color: Theme.accent.opacity(0.30), radius: 12, x: 0, y: 6)

            VStack(alignment: .leading, spacing: 2) {
                Text("实况壁纸")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("保存实况照片 · 点亮锁屏动态壁纸")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
            }

            Spacer(minLength: 0)

            Text("iOS 17+")
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.8))
        }
        .padding(.top, 4)
    }

    private var packSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(packs.enumerated()), id: \.element.id) { index, pack in
                    let isSelected = index == selectedIndex
                    Button {
                        selectPack(at: index)
                    } label: {
                        HStack(spacing: 6) {
                            Text("No.\(pack.sku)")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .opacity(isSelected ? 0.55 : 0.45)
                            Text(pack.displayTitle)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(
                            isSelected
                                ? Color(red: 0.12, green: 0.085, blue: 0.03)
                                : Color.white.opacity(0.78)
                        )
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(
                            Capsule().fill(
                                isSelected
                                    ? AnyShapeStyle(
                                        LinearGradient(
                                            colors: [Theme.accentBright, Theme.accent],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    : AnyShapeStyle(Theme.chipFill)
                            )
                        )
                        .overlay(
                            Capsule().stroke(
                                Color.white.opacity(isSelected ? 0.25 : 0.10),
                                lineWidth: 0.8
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(savingSku != nil)
                    .accessibilityLabel("\(pack.displayTitle)，编号 \(pack.sku)")
                    .accessibilityAddTraits(isSelected ? AccessibilityTraits.isSelected : [])
                }
            }
            .padding(.vertical, 1)
        }
    }

    private func previewCard(for pack: WallpaperPack) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 46, style: .continuous)
                .fill(Color.black.opacity(0.55))
                .frame(width: phoneSize.width + 10, height: phoneSize.height + 10)
                .blur(radius: 26)
                .offset(y: 16)

            ZStack {
                LivePhotoPreview(
                    stillURL: pack.stillURL,
                    videoURL: pack.videoURL,
                    placeholder: pack.stillImage
                )
                .id(pack.id)

                // 顶部灵动岛造型
                VStack {
                    Capsule()
                        .fill(Color.black)
                        .frame(width: 62, height: 18)
                        .overlay(alignment: .trailing) {
                            Circle()
                                .fill(Color(red: 0.07, green: 0.08, blue: 0.14))
                                .frame(width: 8, height: 8)
                                .padding(.trailing, 4)
                        }
                        .padding(.top, 11)
                    Spacer()
                }
                .allowsHitTesting(false)

                // 底部操作提示
                VStack {
                    Spacer()
                    HStack(spacing: 5) {
                        Image(systemName: "hand.tap.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("长按播放实况")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.white.opacity(0.94))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.42), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.8))
                    .padding(.bottom, 16)
                }
                .allowsHitTesting(false)
            }
            .frame(width: phoneSize.width, height: phoneSize.height)
            .clipShape(RoundedRectangle(cornerRadius: 38, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 38, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.42),
                                Color.white.opacity(0.08),
                                Color.black.opacity(0.55)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.4
                    )
            )
            .shadow(color: Color.black.opacity(0.58), radius: 26, x: 0, y: 18)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
        .padding(.bottom, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pack.displayTitle) 实况壁纸动态预览")
    }

    private func infoBlock(for pack: WallpaperPack) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                Text(pack.displayTitle)
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("No.\(pack.sku)")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Theme.accent.opacity(0.13)))
                    .overlay(Capsule().stroke(Theme.accent.opacity(0.30), lineWidth: 0.8))
            }
            Text(pack.metaText)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
        }
        .multilineTextAlignment(.center)
    }

    private func saveButton(for pack: WallpaperPack) -> some View {
        let isSaving = savingSku == pack.id
        let isSaved = savedSkus.contains(pack.id)

        return Button {
            save(pack)
        } label: {
            HStack(spacing: 9) {
                if isSaving {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(Color(red: 0.12, green: 0.085, blue: 0.03))
                        .scaleEffect(0.85)
                    Text("正在保存到相册…")
                } else if isSaved {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 17, weight: .bold))
                    Text("已保存 · 再存一张")
                } else {
                    Image(systemName: "square.and.arrow.down.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text("保存实况照片到相册")
                }
            }
            .font(.system(size: 16.5, weight: .bold, design: .rounded))
            .foregroundStyle(Color(red: 0.11, green: 0.08, blue: 0.03))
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
            .shadow(color: Color(hex: 0xFF9A55).opacity(isSaving ? 0.12 : 0.34), radius: 18, x: 0, y: 8)
            .opacity(isSaving ? 0.86 : 1)
        }
        .buttonStyle(.plain)
        .disabled(savingSku != nil)
        .accessibilityLabel(isSaved ? "已保存到相册，再次保存一张实况照片" : "保存实况照片到相册")
        .accessibilityHint("保存后会弹出设为锁屏动态壁纸的 4 步引导")
    }

    private func savedBanner() -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Theme.success)

            VStack(alignment: .leading, spacing: 3) {
                Text("已保存到「照片」最近项目")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(.white)
                Text("现在打开「照片」App，按下面 4 步把它设为锁屏动态壁纸。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.secondaryText)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.success.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.success.opacity(0.30), lineWidth: 0.8)
        )
    }

    private var privacyNote: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.tertiaryText)
                .padding(.top, 1)
            Text("仅申请「添加照片」权限，不读取、不上传你的相册内容")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.tertiaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.12))
                    .frame(width: 78, height: 78)
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(Theme.accent)
            }
            Text("还没有壁纸素材")
                .font(.system(size: 21, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("在项目根目录运行：\n./live-wallpaper-ios/scripts/sync_packs.sh\n把 wallpaper-pack 生成的编号包同步进来，重新编译即可看到壁纸。")
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.horizontal, 30)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            ZStack {
                Color(red: 0.03, green: 0.035, blue: 0.065)
                RadialGradient(
                    colors: [Theme.accentDeep.opacity(0.20), .clear],
                    center: .center,
                    startRadius: 20,
                    endRadius: 340
                )
            }
            .ignoresSafeArea()
        )
    }

    // MARK: - Actions

    private func selectPack(at index: Int) {
        guard index != selectedIndex, packs.indices.contains(index), savingSku == nil else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        withAnimation(.easeInOut(duration: 0.22)) {
            selectedIndex = index
        }
    }

    private func save(_ pack: WallpaperPack) {
        guard savingSku == nil else { return }
        savingSku = pack.id
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        Task { @MainActor in
            defer { savingSku = nil }
            do {
                try await LivePhotoSaver.save(pack: pack)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) {
                    _ = savedSkus.insert(pack.id)
                }
                savingSku = nil
                // 先让按钮切换到“已保存”，再弹出 4 步引导。
                try? await Task.sleep(nanoseconds: 220_000_000)
                savedSheetPack = pack
            } catch let error as LivePhotoSaveError {
                alertInfo = AlertInfo(
                    title: "无法保存到相册",
                    message: error.errorDescription ?? "请稍后重试。",
                    showSettings: error.needsSettings
                )
            } catch {
                alertInfo = AlertInfo(
                    title: "保存失败",
                    message: error.localizedDescription,
                    showSettings: false
                )
            }
        }
    }
}

// MARK: - Saved Guide Sheet

private struct SavedGuideSheet: View {
    let pack: WallpaperPack
    @Environment(\.dismiss) private var dismiss

    var body: some View {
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
                colors: [Theme.success.opacity(0.10), .clear],
                center: .top,
                startRadius: 10,
                endRadius: 380
            )
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    VStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Theme.success.opacity(0.14))
                                .frame(width: 66, height: 66)
                            Circle()
                                .stroke(Theme.success.opacity(0.38), lineWidth: 1)
                                .frame(width: 66, height: 66)
                            Image(systemName: "checkmark")
                                .font(.system(size: 27, weight: .heavy))
                                .foregroundStyle(Theme.success)
                        }

                        VStack(spacing: 5) {
                            Text("已保存到「照片」")
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                            Text("\(pack.displayTitle) · No.\(pack.sku)")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.accent)
                            Text("在「照片」的最近项目中找到它，按下面 4 步设为锁屏动态壁纸。")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.secondaryText)
                                .multilineTextAlignment(.center)
                                .lineSpacing(3)
                                .padding(.horizontal, 8)
                        }
                    }
                    .padding(.top, 20)

                    SetupGuideView(highlighted: true)

                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.tertiaryText)
                            .padding(.top, 1)
                        Text("仅申请「添加照片」权限，不读取、不上传你的相册内容")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Theme.tertiaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 8)
                }
                .padding(.horizontal, 20)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                dismiss()
            } label: {
                Text("知道了，去「照片」设置")
                    .font(.system(size: 16.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.11, green: 0.08, blue: 0.03))
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        LinearGradient(
                            colors: [Color(hex: 0xFFD995), Color(hex: 0xFFB45E), Color(hex: 0xFF9257)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Capsule()
                    )
                    .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 0.8))
                    .shadow(color: Color(hex: 0xFF9A55).opacity(0.28), radius: 16, x: 0, y: 6)
            }
            .buttonStyle(.plain)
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
        .preferredColorScheme(.dark)
    }
}

// MARK: - Supporting Views & Types

private struct AlertInfo: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let showSettings: Bool
}

private struct WallpaperBackdrop: View {
    let image: UIImage?

    var body: some View {
        ZStack {
            Color(red: 0.028, green: 0.032, blue: 0.06)

            GeometryReader { proxy in
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .blur(radius: 52, opaque: true)
                        .scaleEffect(1.22)
                        .opacity(0.66)
                }
            }

            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.34), location: 0.0),
                    .init(color: Color.black.opacity(0.58), location: 0.42),
                    .init(color: Color.black.opacity(0.86), location: 0.80),
                    .init(color: Color.black.opacity(0.94), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}
