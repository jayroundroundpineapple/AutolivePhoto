import SwiftUI

struct ColorGradePanel: View {
    @ObservedObject var app: AppState
    @EnvironmentObject var l10n: L10n

    var body: some View {
        GlassCard(cornerRadius: 16) {
            VStack(spacing: 0) {
                // ── Header row (always visible) ────────────────────────────
                Button {
                    withAnimation(.spring(duration: 0.25)) { app.colorPanelExpanded.toggle() }
                } label: {
                    HStack(spacing: 10) {
                        Label(l10n.colorGradeTitle, systemImage: "camera.filters")
                            .font(.system(size: 13, weight: .semibold))
                        if !app.colorGrade.isIdentity {
                            Text("●").font(.system(size: 8)).foregroundColor(.accentColor)
                        }
                        Spacer()
                        Image(systemName: app.colorPanelExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10)).foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                }
                .buttonStyle(.plain)

                // ── Sliders (expandable) ────────────────────────────────────
                if app.colorPanelExpanded {
                    Divider().opacity(0.12)
                    VStack(spacing: 8) {
                        colorSliderRow(l10n.exposure,   value: $app.colorGrade.exposure,   range: -3...3,     neutral: 0)
                        colorSliderRow(l10n.contrast,   value: $app.colorGrade.contrast,   range: 0.5...1.5,  neutral: 1)
                        colorSliderRow(l10n.brightness, value: $app.colorGrade.brightness, range: -0.5...0.5, neutral: 0)
                        colorSliderRow(l10n.highlights, value: $app.colorGrade.highlights, range: 0...1,      neutral: 1)
                        colorSliderRow(l10n.shadows,    value: $app.colorGrade.shadows,    range: 0...1,      neutral: 0)
                        colorSliderRow(l10n.saturation, value: $app.colorGrade.saturation, range: 0...2,      neutral: 1)
                        colorSliderRow(l10n.vibrance,   value: $app.colorGrade.vibrance,   range: -1...1,     neutral: 0)
                        colorSliderRow(l10n.sharpness,  value: $app.colorGrade.sharpness,  range: 0...2,      neutral: 0)
                        Divider().opacity(0.1)
                        colorSliderRow(l10n.warmth,     value: $app.colorGrade.warmth,     range: -100...100, neutral: 0)
                        colorSliderRow(l10n.tint,       value: $app.colorGrade.tint,       range: -100...100, neutral: 0)

                        if !app.colorGrade.isIdentity {
                            Button { app.colorGrade = .identity; app.scheduleGradePreview() } label: {
                                Label(l10n.resetGrade, systemImage: "arrow.counterclockwise")
                                    .font(.system(size: 11)).foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 2)
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 14).padding(.top, 8)
                }
            }
        }
    }

    @ViewBuilder
    private func colorSliderRow(_ label: String,
                                 value: Binding<Double>,
                                 range: ClosedRange<Double>,
                                 neutral: Double) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 52, alignment: .trailing)
                .foregroundColor(.secondary)
            Slider(value: value, in: range)
                .onChange(of: value.wrappedValue) { _ in app.scheduleGradePreview() }
            let delta = value.wrappedValue - neutral
            Text(delta == 0 ? "—" : String(format: "%+.2f", delta))
                .font(.system(size: 10, design: .monospaced))
                .frame(width: 40, alignment: .trailing)
                .foregroundColor(delta == 0 ? .secondary.opacity(0.4) : .accentColor)
            Button { value.wrappedValue = neutral; app.scheduleGradePreview() } label: {
                Circle()
                    .fill(delta == 0 ? Color.clear : Color.accentColor)
                    .frame(width: 7, height: 7)
                    .overlay(Circle().stroke(Color.secondary.opacity(0.3), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .help("Reset to neutral")
        }
    }
}
