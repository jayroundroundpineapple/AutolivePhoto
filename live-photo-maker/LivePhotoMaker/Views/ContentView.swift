import SwiftUI
import AVKit
import AVFoundation
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var app = AppState()
    @StateObject private var l10n = L10n.shared

    var body: some View {
        ZStack {
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                .ignoresSafeArea()
            HStack(spacing: 0) {
                if app.workMode == .singleMedia && !app.fileQueue.isEmpty {
                    SidebarView(app: app)
                    Divider().opacity(0.2)
                }
                mainEditingArea
            }
        }
        .frame(minWidth: app.workMode == .automation
            ? 1040
            : (app.isPortraitVideo
                ? (app.fileQueue.isEmpty ? 920 : 1120)
                : (app.fileQueue.isEmpty ? 800 : 1000)),
               minHeight: 700)
        .alert("Error", isPresented: $app.showError) { Button("OK") {} } message: { Text(app.errorMessage) }
        .onDrop(of: [.fileURL], isTargeted: $app.isDragOver) { app.handleDrop(providers: $0) }
        .onOpenURL { url in app.openExternalURL(url) }
        .environmentObject(l10n)
    }

    // ── Main editing area ───────────────────────────────────────────────────────

    private var mainEditingArea: some View {
        VStack(spacing: 0) {
            topBar
            if app.workMode == .automation {
                SceneAutomationView(app: app)
            } else if let player = app.player {
                if app.isPortraitVideo {
                    portraitLayout(player: player)
                } else {
                    landscapeLayout(player: player)
                }
            } else {
                dropZoneView
            }
        }
    }

    private var topBar: some View {
        HStack {
            Text("LivePhotoMaker")
                .font(.system(size: 18, weight: .bold, design: .rounded))

            Picker("", selection: $app.workMode) {
                Text(l10n.workModeSingleMedia).tag(AppWorkMode.singleMedia)
                Text(l10n.workModeAutomation).tag(AppWorkMode.automation)
            }
            .pickerStyle(.segmented)
            .frame(width: 240)
            .padding(.leading, 8)

            if app.workMode == .singleMedia, let url = app.videoURL {
                Text(url.lastPathComponent)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.1), lineWidth: 0.5))
            }
            Spacer()
            if app.workMode == .singleMedia && app.isImageMode {
                Label(l10n.imageBadge, systemImage: "livephoto")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.2))
                    .foregroundColor(.accentColor)
                    .clipShape(Capsule())
            } else if app.workMode == .singleMedia && app.processor.isHDR {
                Label(l10n.hdrBadge, systemImage: "sparkles.tv")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.purple.opacity(0.2))
                    .foregroundColor(.purple)
                    .clipShape(Capsule())
            }
            Button { l10n.toggleLanguage() } label: {
                Text(l10n.langToggleLabel)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .frame(width: 26, height: 20)
                    .padding(.horizontal, 4)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.1), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .help(l10n.langToggleTooltip)
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
    }

    // ── Portrait: controls left ↔ video right ───────────────────────────────────

    private func portraitLayout(player: AVPlayer) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 16) {
                        if app.isImageMode {
                            ImageTemplatesPanel(app: app).padding(.horizontal, 16)
                        } else {
                            timelineSection.padding(.horizontal, 16)
                        }
                        quickControlsSection.padding(.horizontal, 20).padding(.top, -4)
                        ExportSettingsPanel(app: app).padding(.horizontal, 16)
                        ColorGradePanel(app: app).padding(.horizontal, 16).padding(.bottom, 16)
                    }
                    .padding(.vertical, 16)
                }
                Divider().opacity(0.12)
                ExportActionsBar(app: app)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial)
                    .overlay(Rectangle().fill(.white.opacity(0.05)).frame(height: 0.5), alignment: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().opacity(0.2)
            GlassCard(cornerRadius: 16) {
                VideoPlayerView(player: player)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // ── Landscape: video top, controls below ────────────────────────────────────

    private func landscapeLayout(player: AVPlayer) -> some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(spacing: 20) {
                    GlassCard(cornerRadius: 16) {
                        VideoPlayerView(player: player)
                            .frame(minHeight: 420, maxHeight: 620)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .padding(.horizontal, 24)
                    if app.isImageMode {
                        ImageTemplatesPanel(app: app).padding(.horizontal, 24)
                    } else {
                        timelineSection.padding(.horizontal, 24)
                    }
                    quickControlsSection.padding(.horizontal, 28).padding(.top, -4)
                    ExportSettingsPanel(app: app).padding(.horizontal, 24)
                    ColorGradePanel(app: app).padding(.horizontal, 24).padding(.bottom, 100)
                }
            }
            VStack(spacing: 0) {
                Divider().opacity(0.1)
                ExportActionsBar(app: app)
                    .padding(.horizontal, 32)
                    .frame(height: 76)
            }
            .background(.ultraThinMaterial)
            .overlay(Rectangle().fill(.white.opacity(0.05)).frame(height: 0.5), alignment: .top)
        }
    }

    // ── Shared layout sections ──────────────────────────────────────────────────

    private var timelineSection: some View {
        GlassCard {
            TimelineView(
                duration: app.processor.duration,
                coverTime: $app.coverTime,
                startTime: $app.startTime,
                endTime:   $app.endTime,
                thumbnails: app.thumbnails,
                coverFramePreview: app.gradedCoverPreview ?? app.coverFramePreview
            )
            .padding(.top, app.coverFramePreview != nil ? 90 : 0)
        }
        .onChange(of: app.coverTime) { newTime in app.updateCoverPreview(at: newTime) }
    }

    private var quickControlsSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Toggle(isOn: $app.isLoopPreview) {
                    Label(l10n.loopPreview, systemImage: "repeat").font(.system(size: 12))
                }
                .toggleStyle(.checkbox)
                .onChange(of: app.isLoopPreview) { on in
                    if on { app.startLoopPreview() } else { app.stopLoopPreview() }
                }
                .onChange(of: app.startTime) { _ in app.onClipBoundaryChanged() }
                .onChange(of: app.endTime)   { _ in app.onClipBoundaryChanged() }
                if app.isLoopPreview {
                    Text("\(app.formatTime(app.startTime)) – \(app.formatTime(app.endTime))")
                        .font(.caption).foregroundColor(.secondary).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.ultraThinMaterial).clipShape(Capsule())
                }
                Spacer()
                if !app.isImageMode {
                    Button(action: app.seekToCover) {
                        Label(l10n.seekToCover, systemImage: "camera.viewfinder").font(.system(size: 11))
                    }
                    .buttonStyle(.bordered).controlSize(.small)
                    .help(l10n.seekTooltip)
                }
            }
            HStack(spacing: 12) {
                // Auto Enhance toggle
                Toggle(isOn: $app.autoEnhanceEnabled) {
                    Label(l10n.autoEnhance, systemImage: "wand.and.stars")
                        .font(.system(size: 12))
                }
                .toggleStyle(.checkbox)
                .onChange(of: app.autoEnhanceEnabled) { on in
                    if on { app.runAutoEnhance() }
                    else  { app.autoFilterParams = []; app.scheduleGradePreview(); app.updatePlayerComposition() }
                }
                if app.autoEnhanceEnabled {
                    Text("✓").font(.caption).foregroundColor(.green)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.green.opacity(0.12)).clipShape(Capsule())
                }

                if !app.isImageMode {
                    Divider().frame(height: 14).opacity(0.3)

                    // Slow Motion toggle
                    Toggle(isOn: $app.slowMotionEnabled) {
                        Label(l10n.slowMotion, systemImage: "tortoise")
                            .font(.system(size: 12))
                    }
                    .toggleStyle(.checkbox)
                    .onChange(of: app.slowMotionEnabled) { _ in
                        // If loop preview is running, restart it at new rate
                        if app.isLoopPreview { app.startLoopPreview() }
                    }
                    if app.slowMotionEnabled {
                        Text(l10n.slowMotionNote)
                            .font(.caption).foregroundColor(.orange)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Color.orange.opacity(0.12)).clipShape(Capsule())
                    }
                }

                Spacer()
            }
        }
    }

    // ── Drop zone ───────────────────────────────────────────────────────────────

    private var dropZoneView: some View {
        VStack(spacing: 24) {
            Spacer()
            ZStack {
                Circle()
                    .fill(app.isDragOver ? Color.accentColor.opacity(0.15) : Color.white.opacity(0.05))
                    .frame(width: 120, height: 120)
                Image(systemName: "video.badge.plus")
                    .font(.system(size: 48))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundColor(app.isDragOver ? .accentColor : .secondary)
            }
            VStack(spacing: 8) {
                Text(l10n.dropTitle)
                    .font(.system(size: 20, weight: .semibold))
                Text(l10n.dropSubtitle)
                    .font(.subheadline).foregroundColor(.secondary)
            }
            HStack(spacing: 12) {
                Button(l10n.selectFile) { app.openVideoFile() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .keyboardShortcut("o", modifiers: .command)
                Button {
                    app.workMode = .automation
                } label: {
                    Label(l10n.workModeAutomation, systemImage: "wand.and.stars")
                }
                .buttonStyle(.bordered).controlSize(.large)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(.white.opacity(0.02))
                .overlay(
                    RoundedRectangle(cornerRadius: 24)
                        .strokeBorder(app.isDragOver ? Color.accentColor : Color.secondary.opacity(0.2),
                                      style: StrokeStyle(lineWidth: 2, dash: [6]))
                )
                .padding(40)
        )
    }
}
