import SwiftUI

struct SetupGuideView: View {
    let highlighted: Bool

    private struct Step: Identifiable {
        let id: Int
        let icon: String
        let title: String
        let detail: String
    }

    private static let steps: [Step] = [
        Step(
            id: 1,
            icon: "photo.on.rectangle.angled",
            title: "打开「照片」，找到刚保存的实况照片",
            detail: "打开系统「照片」App，在「最近项目」里找到它（左上角带有 LIVE 标记）。"
        ),
        Step(
            id: 2,
            icon: "square.and.arrow.up",
            title: "点「分享」→「用作墙纸」",
            detail: "轻点左下角的分享按钮，向上滑动菜单，选择「用作墙纸」。"
        ),
        Step(
            id: 3,
            icon: "livephoto",
            title: "确认「实况」/ 播放按钮已点亮",
            detail: "在预览页轻点左下角的「实况」图标，让按钮保持点亮，并双指缩放、拖动调整构图。"
        ),
        Step(
            id: 4,
            icon: "checkmark.rectangle.stack",
            title: "点「添加」，设为锁定屏幕",
            detail: "轻点「添加」→ 选「设为墙纸组合」或「自定主屏幕」→「完成」。主屏幕只显示静态封面，动态效果在锁屏播放。"
        )
    ]

    private static let tips: [String] = [
        "支持 iPhone、iOS 17 及以上；实况壁纸只在锁定屏幕播放，主屏幕不会动。",
        "设置后，每次点亮或唤醒屏幕时会自动播放一遍，播完停在封面，不会无限循环。",
        "低电量模式，或「辅助功能 → 动态效果 → 减弱动态效果」开启时，动态壁纸会被暂停。",
        "也可以从「设置 → 墙纸 → 添加新墙纸 → 照片 → 实况照片」进入，选好照片后同样要打开播放按钮。不同系统版本按钮文案略有差异。"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            VStack(spacing: 0) {
                ForEach(Self.steps) { step in
                    stepRow(step)
                    if step.id != Self.steps.count {
                        Rectangle()
                            .fill(Color.white.opacity(0.07))
                            .frame(height: 0.8)
                            .padding(.leading, 42)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 5) {
                    Image(systemName: "lightbulb.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    Text("播放小贴士")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                }

                ForEach(Self.tips, id: \.self) { tip in
                    HStack(alignment: .top, spacing: 7) {
                        Circle()
                            .fill(Color.white.opacity(0.34))
                            .frame(width: 4, height: 4)
                            .padding(.top, 6)
                        Text(tip)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.secondaryText)
                            .lineSpacing(2.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.24))
            )
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(
                    highlighted ? Theme.accent.opacity(0.55) : Theme.hairline,
                    lineWidth: highlighted ? 1.3 : 0.8
                )
        )
        .shadow(
            color: highlighted ? Theme.accent.opacity(0.14) : Color.black.opacity(0.18),
            radius: 22,
            x: 0,
            y: 10
        )
        .animation(.easeInOut(duration: 0.3), value: highlighted)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.16))
                    .frame(width: 36, height: 36)
                Image(systemName: "lock.iphone")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("设为锁屏动态壁纸")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("保存后按 4 步操作 · iPhone · iOS 17 及以上")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
            }

            Spacer(minLength: 0)
        }
    }

    private func stepRow(_ step: Step) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.12))
                    .frame(width: 30, height: 30)
                Text("\(step.id)")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.accent)
            }
            .overlay(
                Circle().stroke(Theme.accent.opacity(0.34), lineWidth: 0.8)
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: step.icon)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    Text(step.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(step.detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.secondaryText)
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 11)
    }
}
