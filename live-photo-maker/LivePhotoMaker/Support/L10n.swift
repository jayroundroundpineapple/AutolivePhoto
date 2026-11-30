import Foundation

// ── Language ──────────────────────────────────────────────────────────────────
enum AppLanguage: String, CaseIterable, Identifiable {
    case zh = "zh"
    case en = "en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .zh: return "中文"
        case .en: return "English"
        }
    }
}

// ── L10n manager (ObservableObject so views auto-update) ──────────────────────
final class L10n: ObservableObject {
    static let shared = L10n()

    @Published var lang: AppLanguage {
        didSet { UserDefaults.standard.set(lang.rawValue, forKey: "appLang") }
    }

    private init() {
        let saved = UserDefaults.standard.string(forKey: "appLang") ?? "zh"
        lang = AppLanguage(rawValue: saved) ?? .zh
    }

    /// Return the Chinese or English string based on current language.
    func t(_ zh: String, _ en: String) -> String {
        lang == .zh ? zh : en
    }

    // ── Cached string constants ───────────────────────────────────────────────
    var appName: String          { "LivePhotoMaker" }

    // Top bar
    var hdrBadge: String         { "HDR" }
    var imageBadge: String       { t("静态图模板", "Photo Templates") }
    var changeVideo: String      { t("更换素材", "Change Media") }

    // File sidebar
    var filesHeader: String      { t("文件", "FILES") }
    var addVideos: String        { t("添加视频或图片", "Add videos or images") }

    // Drop zone
    var dropTitle: String        { t("拖入视频或静态图片", "Drop video or photo here") }
    var dropSubtitle: String     { t("视频支持 MOV/MP4/M4V · 图片支持 JPG/PNG/HEIC/WebP 一键套用 6 款实况模板", "Videos (MOV, MP4, M4V) or Photos (JPG, PNG, HEIC, WebP) → 6 Live Photo templates") }
    var selectFile: String       { t("选择文件", "Select File") }

    // Timeline
    var timeline: String         { t("时间轴", "Timeline") }
    var startLabel: String       { t("起点", "Start") }
    var endLabel: String         { t("终点", "End") }
    var coverLabel: String       { t("封帧", "Cover") }
    var clipDuration: String     { t("片段时长:", "Clip duration:") }
    var totalDuration: String    { t("总时长:", "Total:") }

    // Quick controls
    var loopPreview: String      { t("循环预览", "Loop Preview") }
    var seekToCover: String      { t("跳到封帧", "Seek to Cover") }
    var seekTooltip: String      { t("跳到封面帧所在位置", "Jump playhead to the selected cover frame position") }

    // Platform presets
    var optimizedFor: String     { t("优化导出:", "Optimized for:") }
    var myPresets: String        { t("我的预设:", "My Presets:") }
    var presetCustom: String     { t("自定义", "Custom") }

    // Save preset
    var presetNamePlaceholder: String { t("预设名称...", "Name...") }
    var save: String             { t("保存", "Save") }
    var savePresetTooltip: String { t("保存当前导出设置为预设", "Save current export settings as a named preset") }

    // Codec row
    var codecLabel: String       { t("编码", "Codec") }
    var codecH264Note: String    { t("兼容性好，文件较大", "Compatible · larger file") }
    var codecHevcNote: String    { t("文件较小，需 macOS 10.13+", "Smaller file · requires macOS 10.13+") }

    // Resolution row
    var resolutionLabel: String  { t("分辨率", "Resolution") }

    // Quality row
    var qualityLabel: String     { t("画质", "Quality") }

    // Frame rate row
    var frameRateLabel: String   { t("帧率", "Frame Rate") }
    var preservesFps: String     { t("※ 保持原始帧率", "※ preserves source fps") }

    // HDR row
    var hdrLabel: String         { t("HDR", "HDR") }
    var exportHDR: String        { t("导出 HDR", "Export HDR") }
    var hdrOnNote: String        { t("HEVC / H.265 — HLG 直通", "HEVC / H.265 — HLG preserved") }
    var hdrOffNote: String       { t("H.264 — tone-map 转 SDR", "H.264 — tone-mapped to SDR") }

    // Audio row
    var audioLabel: String       { t("音频", "Audio") }
    var muteLabel: String        { t("静音", "Mute") }
    var muteOnNote: String       { t("导出的 Live Photo 无声", "No audio in exported Live Photo") }
    var muteOffNote: String      { t("保留原始音频", "Keep original audio") }

    // XHS warning
    func xhsWarning(cur: Double, max: Double) -> String {
        t("片段 \(String(format: "%.1f", cur))s 超过 \(String(format: "%.1f", max))s，小红书 Live Photo 动效可能失效",
          "Clip \(String(format: "%.1f", cur))s exceeds \(String(format: "%.1f", max))s, XHS Live Photo effect may not play")
    }
    var autoCrop: String         { t("自动裁剪", "Auto Trim") }
    var removeFromList: String   { t("从列表移除", "Remove from List") }
    var moveToTrash: String      { t("移到废纸篓", "Move to Trash") }

    // Export bar
    var createLivePhoto: String  { t("创建 Live Photo", "Create Live Photo") }
    var saveToPhotos: String     { t("存入相册", "Save to Photos") }

    // Status messages (set on @MainActor, so L10n.shared access is fine)
    var statusExtractingCover: String   { t("提取封帧中...", "Extracting cover…") }
    var statusExportingClip: String     { t("导出视频片段...", "Exporting video clip…") }
    var statusExportCancelled: String   { t("已取消", "Export cancelled.") }
    var statusCreatingPair: String      { t("生成 Live Photo 配对...", "Creating Live Photo pair…") }
    var statusImporting: String         { t("导入相册...", "Importing to Photos…") }
    var statusSavedToPhotos: String     { t("Live Photo 已保存到相册！", "Live Photo saved to Photos!") }
    var statusExportingVideo: String    { t("导出视频...", "Exporting video...") }
    var statusExportComplete: String    { t("视频导出完成", "Video export complete.") }

    func statusSaved(img: String, vid: String) -> String {
        t("已保存！\(img) + \(vid)", "Saved! \(img) + \(vid)")
    }

    // Color grade panel
    var colorGradeTitle: String  { t("调色", "Color Grade") }
    var autoEnhance: String      { t("自动增强", "Auto Enhance") }
    var resetGrade: String       { t("重置参数", "Reset") }
    var exposure: String         { t("曝光", "Exposure") }
    var contrast: String         { t("对比度", "Contrast") }
    var brightness: String       { t("亮度", "Brightness") }
    var highlights: String       { t("高光", "Highlights") }
    var shadows: String          { t("阴影", "Shadows") }
    var saturation: String       { t("饱和度", "Saturation") }
    var vibrance: String         { t("鲜艳度", "Vibrance") }
    var sharpness: String        { t("清晰度", "Sharpness") }
    var warmth: String           { t("色温", "Warmth") }
    var tint: String             { t("色调", "Tint") }
    var autoEnhanceStale: String { t("选区已更改，请重新触发自动增强", "Clip changed — re-enable Auto Enhance") }
    var slowMotion: String       { t("慢动作 0.5×", "Slow Mo 0.5×") }
    var slowMotionNote: String   { t("导出时选区时长将变为 2×", "Export duration ×2") }

    // Language toggle
    var langToggleLabel: String  { lang == .zh ? "EN" : "中" }
    var langToggleTooltip: String { lang == .zh ? "Switch to English" : "切换到中文" }

    // Image-to-Live templates
    var categoryFood: String            { t("美食 / 食堂", "Food & Dining") }
    var categoryMirrorSelfie: String    { t("对镜自拍", "Mirror Selfie") }
    var mirrorSelfieComingTitle: String { t("对镜自拍实况模板预留位", "Mirror Selfie Templates Coming Next") }
    var mirrorSelfieComingDesc: String  { t("已为你分好类，后续新增对镜自拍专属实况动作（如对焦呼吸、微晃摆拍、光影轮廓等）后会直接展示在这里，支持一键预览与批量导出。", "Category ready. Once mirror-selfie motion templates are added, they will appear here for live preview and batch export.") }
    var switchToFoodCategory: String    { t("切回美食 / 食堂模板", "Switch to Food & Dining") }

    func templatesHeader(count: Int) -> String {
        t("动态实况模板（\(count) 款）", "Live Motion Templates (\(count))")
    }
    var templatesEmptyTitle: String     { t("动态实况模板", "Live Motion Templates") }
    var templateDurationLabel: String   { t("实况时长:", "Duration:") }
    var engineLocalBadge: String        { t("本地免费", "Local Free") }
    var engineAIBadge: String           { t("Gemini AI", "Gemini AI") }
    var useGeminiAIToggle: String       { t("使用 Gemini AI 生成真动态", "Use Gemini AI Motion") }
    var geminiKeyButton: String         { t("API Key 设置", "API Key") }
    var geminiKeyConfigured: String     { t("Key 已配置", "Key ready") }
    var geminiKeyMissing: String        { t("未配置 Key（仅本地模板）", "No Key (local only)") }
    var geminiSettingsTitle: String     { t("Gemini 图生视频设置", "Gemini Image-to-Video Setup") }
    var geminiKeyPlaceholder: String    { t("粘贴 GEMINI_API_KEY...", "Paste GEMINI_API_KEY...") }
    var geminiSettingsHint: String      { t("未填写时全部模板均可在本地零成本秒出；填写后可对热气/光影等模板启用 gemini-omni-1.2-flash 生成真实动态。", "Without a key, all templates run free locally. With a key, Gemini Omni 1.2 Flash generates real AI motion.") }
    var generateAIPreview: String       { t("生成 AI 预览", "Generate AI Preview") }
    var aiPreviewReady: String          { t("AI 动态已就绪", "AI Clip Ready") }
    func batchExportAll(count: Int) -> String {
        t("批量导出全套 \(count) 个模板", "Export All \(count) Templates")
    }
    func batchSaveAllPhotos(count: Int) -> String {
        t("全套 \(count) 个存入相册", "Save All \(count) to Photos")
    }
    var aiTag: String                   { t("AI 推荐", "AI") }

    var tplHandheldName: String         { t("手持呼吸微晃", "Handheld Live") }
    var tplHandheldDesc: String         { t("极微幅自然手抖，还原 iPhone 随手拍", "Ultra-subtle natural iPhone micro-sway") }
    var tplFocusPullName: String        { t("失焦→合焦抓拍", "Focus Pull Snap") }
    var tplFocusPullDesc: String        { t("开场微虚焦，瞬间拉清定格", "Soft blur snap into crisp dish focus") }
    var tplSteamingName: String         { t("热气升腾 / 微沸", "Steaming / Simmer") }
    var tplSteamingDesc: String         { t("细缕热气上升+热浪微颤，更自然", "Delicate rising wisps & subtle heat shimmer") }
    var tplSlowZoomName: String         { t("自然近身微推", "Natural Push-In") }
    var tplSlowZoomDesc: String         { t("轻微前探并合焦锁定，告别 PPT 缩放", "Subtle handheld lean-in with focus settle") }
    var tplSunlightName: String         { t("窗边光影微闪", "Warm Sunlight") }
    var tplSunlightDesc: String         { t("午后暖光微拂与反光呼吸感", "Soft window light & warm glow drift") }
    var tplDollyHoldName: String        { t("轻晃推近+定格", "Dolly + Hold") }
    var tplDollyHoldDesc: String        { t("先微动推近，尾帧稳稳定格封面", "Gentle push-in settling to crisp hold") }

    var statusRenderingPreview: String  { t("正在生成模板预览...", "Rendering template preview…") }
    var statusCallingGemini: String     { t("正在调用 Gemini 生成 AI 动态...", "Generating AI motion via Gemini…") }
    var statusNormalizingAI: String     { t("正在按原图比例裁切并封装...", "Matching photo ratio & encoding…") }
    func statusRenderingTemplate(_ idx: Int, _ total: Int, _ name: String) -> String {
        t("正在生成 (\(idx)/\(total)) \(name)...", "Rendering (\(idx)/\(total)) \(name)…")
    }
    func statusBatchSaved(count: Int) -> String {
        t("已导出全套 \(count) 个实况模板！", "Exported all \(count) Live Photo templates!")
    }
    func statusBatchSavedToPhotos(count: Int) -> String {
        t("全套 \(count) 个实况模板已存入相册！", "Saved all \(count) Live Photos to Photos!")
    }

    // Automation Mode (AI Scene Templates + User Photos -> Live Photos)
    var workModeSingleMedia: String     { t("单素材精修", "Single Media") }
    var workModeAutomation: String      { t("自动化出图转实况", "AI & Batch Live") }
    var sourceSelectionTitle: String    { t("图片来源（可多选）", "Image Sources (Multi-select)") }
    var sourceUseAIToggle: String       { t("AI 模板生图", "AI Scene Generate") }
    var sourceUseLocalToggle: String    { t("使用我自己的图片", "Use My Photos") }
    var sceneTemplatesTitle: String     { t("场景生图模板库", "Scene Templates") }
    var newCategoryButton: String       { t("新建分类", "New Category") }
    var newTemplateFromPhoto: String    { t("从照片新建模板", "New from Photo") }
    var selectTemplatesDir: String      { t("模板库目录", "Templates Dir") }
    var recipePoolTitle: String         { t("菜谱灵感池 & 生图内容", "Meal Ideas & Prompt") }
    var randomRecipesButton: String     { t("随机抽菜", "Random Ideas") }
    var customDishPlaceholder: String   { t("可选：手写想换的菜式/微调要求（留空则按所抽灵感或默认搭配）...", "Optional: custom dish/changes (leave blank to use random idea)…") }
    var aiCountLabel: String            { t("AI 生成张数:", "AI Count:") }
    var myPhotosPoolTitle: String       { t("我的实拍图片池（支持多选）", "My Photos Pool (Multi-select)") }
    var addMyPhotosButton: String       { t("选择多张图片", "Add Photos") }
    var clearMyPhotosButton: String     { t("清空", "Clear") }
    var saveAsTemplateShort: String     { t("存为模板", "Save Template") }
    var motionStrategyLabel: String     { t("实况动效:", "Live Motion:") }
    var reviewBeforeLiveLabel: String   { t("生图/汇总后先确认，再转实况", "Review images before converting to Live Photos") }
    var runAutomationExport: String     { t("一键生成实况并导出", "Auto Generate & Export") }
    var runAutomationPhotos: String     { t("一键生成并存入相册", "Auto Generate to Photos") }
    var confirmConvertExport: String    { t("确认全部转为实况并导出", "Convert All & Export") }
    var confirmConvertPhotos: String    { t("确认全部转为实况存相册", "Convert All to Photos") }
    var rerollImageButton: String       { t("重抽", "Reroll") }
    var previewLiveButton: String       { t("预览实况", "Preview Live") }
    var templateEditorTitleNew: String  { t("从照片创建场景模板", "New Scene Template from Photo") }
    var templateEditorTitleEdit: String { t("编辑场景模板", "Edit Scene Template") }
    var aiAnalyzePhotoButton: String    { t("AI 自动分析固定/可变规则", "AI Analyze Rules") }
    var statusGeneratingAIImage: String { t("正在用模板生成图片...", "Generating image from template…") }
    var statusCandidatesReady: String   { t("待转实况图片已就绪，可逐张确认或直接转换", "Candidates ready for review or conversion.") }
    func statusAutoProgress(_ done: Int, _ total: Int, _ label: String) -> String {
        t("进度 \(done)/\(total)：\(label)", "Step \(done)/\(total): \(label)")
    }

    func toggleLanguage() {
        lang = lang == .zh ? .en : .zh
    }
}
