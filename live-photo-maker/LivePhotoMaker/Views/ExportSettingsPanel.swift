import SwiftUI

struct ExportSettingsPanel: View {
    @ObservedObject var app: AppState
    @EnvironmentObject var l10n: L10n

    var body: some View {
        VStack(spacing: 12) {
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text("Optimized for:")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                        ForEach(PlatformPreset.allCases) { preset in
                            presetButton(preset)
                        }
                        Spacer()
                        savePresetControl
                    }
                    if !app.presetStore.presets.isEmpty {
                        HStack(spacing: 8) {
                            Text("My Presets:")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary.opacity(0.7))
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(app.presetStore.presets) { p in customPresetChip(p) }
                                }
                            }
                        }
                    }
                    if let note = app.platformPreset.note {
                        HStack(spacing: 6) {
                            Image(systemName: "info.circle").font(.caption)
                            Text(note).font(.caption)
                        }
                        .foregroundColor(.secondary)
                    }
                }
            }
            if app.platformPreset == .xiaohongshu,
               let maxDur = app.platformPreset.maxDuration,
               (app.endTime - app.startTime) > maxDur {
                xhsDurationWarning(maxDur: maxDur)
            }
            VStack(spacing: 8) {
                settingsRow(label: l10n.codecLabel, icon: "video.square") {
                    ForEach(ExportCodec.allCases) { c in
                        settingButton(c.rawValue, selected: app.exportSettings.codec == c) {
                            app.exportSettings.codec = c
                            if c == .h264 { app.exportSettings.exportHDR = false }
                            app.markCustom()
                        }
                    }
                    Text(app.exportSettings.codec.note).font(.caption2).foregroundColor(.secondary)
                }
                settingsRow(label: l10n.resolutionLabel, icon: "aspectratio") {
                    ForEach(ExportResolution.allCases) { r in
                        settingButton(r.rawValue, selected: app.exportSettings.resolution == r) {
                            app.exportSettings.resolution = r; app.markCustom()
                        }
                    }
                }
                settingsRow(label: l10n.qualityLabel, icon: "slider.horizontal.3") {
                    ForEach(ExportQuality.allCases) { q in
                        settingButton(q.rawValue, selected: app.exportSettings.quality == q) {
                            app.exportSettings.quality = q; app.markCustom()
                        }
                    }
                    let mbps = app.exportSettings.quality.approxMbps(
                        codec: app.exportSettings.codec, resolution: app.exportSettings.resolution)
                    if !mbps.isEmpty {
                        Text(mbps)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.white.opacity(0.1)).clipShape(Capsule())
                    }
                }
                settingsRow(label: l10n.frameRateLabel, icon: "film.stack") {
                    ForEach(ExportFrameRate.allCases) { f in
                        settingButton(f.rawValue, selected: app.exportSettings.frameRate == f) {
                            app.exportSettings.frameRate = f; app.markCustom()
                        }
                    }
                    Text("※ preserves source fps")
                        .font(.caption2).foregroundColor(.secondary.opacity(0.6))
                }
                if app.processor.isHDR {
                    settingsRow(label: l10n.hdrLabel, icon: "sun.max.fill") {
                        Toggle(isOn: Binding(
                            get: { app.exportSettings.exportHDR },
                            set: { v in
                                app.exportSettings.exportHDR = v
                                if v && app.exportSettings.codec == .h264 { app.exportSettings.codec = .hevc }
                                app.markCustom()
                            }
                        )) { Text(l10n.exportHDR).font(.system(size: 12)) }
                        .toggleStyle(.checkbox)
                        Text(app.exportSettings.exportHDR
                             ? "HEVC / H.265 — HLG preserved"
                             : "H.264 — tone-mapped to SDR")
                            .font(.caption2).foregroundColor(.secondary)
                    }
                }

                if !app.isImageMode {
                    settingsRow(label: l10n.audioLabel, icon: "speaker.wave.2") {
                        Toggle(isOn: Binding(
                            get: { app.exportSettings.muteAudio },
                            set: { v in app.exportSettings.muteAudio = v; app.markCustom() }
                        )) { Text(l10n.muteLabel).font(.system(size: 12)) }
                        .toggleStyle(.checkbox)
                        Text(app.exportSettings.muteAudio ? l10n.muteOnNote : l10n.muteOffNote)
                            .font(.caption2).foregroundColor(.secondary)
                    }
                }
            }
            HStack {
                Spacer()
                Button(l10n.changeVideo) { app.openVideoFile() }
                    .buttonStyle(.link).font(.system(size: 11))
            }
        }
    }

    // ── Component builders ──────────────────────────────────────────────────────

    @ViewBuilder
    private func settingsRow<Content: View>(label: String, icon: String,
                                            @ViewBuilder content: () -> Content) -> some View {
        GlassCard(cornerRadius: 10) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .foregroundColor(.secondary).frame(width: 18)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 72, alignment: .leading)
                content()
                Spacer()
            }
            .padding(.horizontal, 4)
        }
    }

    private func settingButton(_ title: String, selected: Bool,
                                action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(selected ? Color.accentColor.opacity(0.2) : Color.white.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(selected ? Color.accentColor.opacity(0.3) : .clear, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    private func presetButton(_ preset: PlatformPreset) -> some View {
        let isSelected = app.platformPreset == preset && app.activeCustomPreset == nil
        return Button(preset.label) { app.applyPlatformPreset(preset) }
            .buttonStyle(.plain)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(isSelected ? Color.accentColor.opacity(0.2) : Color.white.opacity(0.05))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(isSelected ? Color.accentColor.opacity(0.4) : .white.opacity(0.05), lineWidth: 0.5))
            .font(.system(size: 11, weight: .medium))
    }

    private func customPresetChip(_ preset: SavedPreset) -> some View {
        let isSelected = app.activeCustomPreset?.id == preset.id
        return HStack(spacing: 4) {
            Button(preset.name) { app.applyCustomPreset(preset) }.buttonStyle(.plain)
            Button {
                app.presetStore.delete(preset)
                if isSelected { app.activeCustomPreset = nil }
            } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 10))
            }
            .buttonStyle(.plain).foregroundColor(.secondary.opacity(0.5))
        }
        .font(.system(size: 10))
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(isSelected ? Color.accentColor.opacity(0.25) : Color.white.opacity(0.05))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(isSelected ? Color.accentColor.opacity(0.4) : .white.opacity(0.05), lineWidth: 0.5))
    }

    @ViewBuilder
    private var savePresetControl: some View {
        if app.showingSaveField {
            HStack(spacing: 6) {
                TextField(l10n.presetNamePlaceholder, text: $app.newPresetName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.black.opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .frame(width: 110)
                    .onSubmit { app.commitSavePreset() }
                Button(l10n.save) { app.commitSavePreset() }
                    .buttonStyle(.borderedProminent).controlSize(.small)
                    .disabled(app.newPresetName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("✕") { app.showingSaveField = false; app.newPresetName = "" }
                    .buttonStyle(.plain).foregroundColor(.secondary).font(.system(size: 11))
            }
        } else {
            Button { app.showingSaveField = true } label: {
                Image(systemName: "square.and.arrow.down").font(.system(size: 12))
                    .foregroundColor(.accentColor)
            }
            .buttonStyle(.plain)
            .help(l10n.savePresetTooltip)
        }
    }

    private func xhsDurationWarning(maxDur: Double) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange).font(.system(size: 13))
            Text(l10n.xhsWarning(cur: app.endTime - app.startTime, max: maxDur))
                .font(.system(size: 11, weight: .medium)).foregroundColor(.orange)
            Spacer()
            Button(l10n.autoCrop) {
                if app.isImageMode {
                    app.imageDuration = maxDur
                    app.onImageTemplateParameterChanged()
                } else {
                    app.endTime = min(app.startTime + maxDur, app.processor.duration)
                    if app.coverTime > app.endTime { app.coverTime = app.endTime }
                }
            }
            .buttonStyle(.bordered).tint(.orange).controlSize(.small)
        }
        .padding(10)
        .background(Color.orange.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange.opacity(0.2), lineWidth: 0.5))
    }
}
