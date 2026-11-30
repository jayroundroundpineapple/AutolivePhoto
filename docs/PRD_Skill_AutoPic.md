# PRD：`/autoPic`（`auto-pic`）对话一键生图转实况 Skill

- **所属项目**：`AutolivePhoto`
- **文档版本**：v1.0
- **创建时间**：2026-11-30
- **前提约束**：保留现有桌面端 `LivePhotoMaker.app` 工作台代码不动（留待后续配置 `GEMINI_API_KEY` 后使用）；本需求面向 **Antigravity 对话界面内置生图能力 + 仓库级 Skill**，**无需用户自备生图 API Key**，且随 Git 仓库同步到任意 Mac 使用。

---

## 1. 背景与定位

### 1.1 为什么做 `/autoPic` Skill
1. **免 API Key 零门槛生图**：用户在 Google AI Studio Free Tier 无法直接调通 Gemini 生图接口，但在当前 **Antigravity 对话框内**，Agent 本身可直接调度内置 `image-generator` 能力完成高质量图生图/文生图。
2. **打通「对话生图 → 实况照片」最后一公里**：此前对话里生出的静态图还需手动找文件再拖进 App。通过 `/autoPic` Skill，用户在对话框里发一句文案（或直接说“一键随机出图”），Agent 自动完成 **选模板 → 生图 → 渲染动态 → 封装 Apple Live Photo（HEIC + MOV）→ 导出/存入相册**。
3. **跨电脑即拉即用**：将 Skill 放在 Git 仓库的 `.agents/skills/` 目录下，另一台电脑 `git pull` 后打开 `AutolivePhoto` 工作区即可自动发现并唤醒该 Skill。

### 1.2 与现有桌面端的关系
- **共用同一套底层资产**：直接复用仓库内已入库的 `templates/`（4 套餐饮种子模板、`categories.json`、`recipes_pool.json`）以及未来扩展的 `outfits_pool.json`（对镜自拍穿搭池）。
- **共用同一套实况渲染内核**：Skill 脚本直接编译/调用 [ImageLiveRenderer.swift](file:///Users/admin/Desktop/cxwPro/AutolivePhoto/live-photo-maker/LivePhotoMaker/Services/ImageLiveRenderer.swift) 与 [LivePhotoCreator.swift](file:///Users/admin/Desktop/cxwPro/AutolivePhoto/live-photo-maker/LivePhotoMaker/Services/LivePhotoCreator.swift)，保证产出的实况动效、小红书预设（`H.264 · 720p · 2.5s ≤ 2.8s`）和元数据标准与桌面端完全一致。

---

## 2. Skill 发现与跨设备同步方案

根据 Antigravity 自定义系统规范（Project-Specific Discovery）：

```text
AutolivePhoto/
├── .agents/
│   └── skills/
│       └── auto-pic/
│           ├── SKILL.md                     # Skill 主指令（frontmatter name: auto-pic）
│           ├── scripts/
│           │   ├── auto_live_cli.swift      # 无头 CLI：复用 ImageLiveRenderer + LivePhotoCreator 转实况/存相册
│           │   ├── pick_random.py           # 随机抽取场景模板 / 食材菜谱 / 对镜穿搭组合
│           │   └── install_global.sh        # 可选：软链到 ~/.gemini/config/skills/auto-pic，无工作区时也能用
│           └── references/
│               └── prompt_templates.md      # 饮食/对镜自拍生图真实感约束 & 违禁词避坑清单
├── templates/                               # 共享场景模板与各分类灵感池（Skill 与 App 共用，动态扫描不写死）
│   ├── categories.json                      # 分类列表（支持自由新增 dining / mirror_selfie / 自定义分类）
│   ├── recipes_pool.json                    # 饮食默认灵感池（兼容历史文件）
│   └── <category_id>/
│       ├── pool.json                        # 可选：该分类专属随机灵感池（如穿搭池/饮品池，优先级高于全局）
│       └── <template_id>/
│           ├── template.json                # 模板固定/可变规则、容器浮动约束、推荐动效
│           └── reference.jpg                # 参考底图
└── output/                                  # 默认实况导出目录（已忽略于 .gitignore）
```

- **命名规范说明**：Skill 目录与 `SKILL.md` 的 `name` 字段遵循小写连字符规范 `auto-pic`（在对话中用户输入 `/auto-pic`、`/autoPic` 或自然语言“用 autoPic 生成实况”均会命中该 Skill）。
- **另一台电脑使用方式**：
  1. `git clone` / `git pull` 拉取仓库后，在 Antigravity 中将 `AutolivePhoto` 设为工作区 → 自动识别 `.agents/skills/auto-pic/SKILL.md`；
  2. 若希望在**未打开任何工作区**的对话中也能全局调用，在新电脑执行一次 `./.agents/skills/auto-pic/scripts/install_global.sh`（建立软链接到 `~/.gemini/config/skills/auto-pic`）即可。

---

## 3. 核心业务流程

```mermaid
flowchart TD
    U["用户在对话框触发 /autoPic（输入文案 / 一键随机 / 附带自有图）"] --> P["1. 解析意图与参数"]
    P -->|"指定或随机场景"| T["2. 读取 templates/ 场景模板（饮食 / 对镜自拍）"]
    P -->|"随机食材 / 随机穿搭 / 混合"| R["3. 抽取 recipes_pool.json / outfits_pool.json 或解析用户文案"]
    T --> G["4. Agent 调用内置 image-generator（传入模板参考图 + 锁定/可变规则 + 目标内容）"]
    R --> G
    U -->|"若用户直接上传自有图片"| M["合并用户实拍图与 AI 生图"]
    G --> M
    M --> L["5. 调用无头 Swift CLI（ImageLiveRenderer + LivePhotoCreator）"]
    L --> O["6. 输出 HEIC + MOV 到 output/（可选参数 --to-photos 直接写入「照片」App）"]
    O --> V["7. 对话框返回：生成预览图 + 实况文件路径 + 小红书配套标题/避坑提醒"]
```

---

## 4. 功能详细需求

### 4.1 五种核心使用模式（全部通过自然对话触发）

| 模式 | 用户示例指令 | Skill 自动执行动作 |
|---|---|---|
| **1. 指定文案 + 指定模板** | “`/autoPic` 用食堂黑盘模板，换成清蒸鱼配蒜蓉西兰花和二米饭” | 锁定 `canteen_black_tray` 背景与黑盘三碗风格 → 生成新图 → 智能匹配 `handheld` 转实况 |
| **2. 一键全随机（饮食）** | “`/autoPic` 一键出 3 张减脂餐实况，随机模板随机食材” | 从 `templates/dining/` 随机抽 3 次场景 + 从 `recipes_pool.json` 抽 3 组不重复减脂菜 → 生成 3 张图 → 自动错开分配 `handheld` / `steaming` / `focus_pull` / `zoom_in` → 输出 3 对实况 |
| **3. 一键全随机（对镜自拍，预留扩展）** | “`/autoPic` 来 2 张对镜自拍实况，随机模版随机穿搭” | 从 `templates/mirror_selfie/` 抽镜面背景模板 + 从 `templates/outfits_pool.json` 抽日常减脂/居家/通勤穿搭 → 生图 → 套用对镜自拍实况动效 |
| **4. 混合 / 自带图片转实况** | “`/autoPic` 把我发你的这 2 张图直接转实况，再按居家模板补 1 张番茄面” | 2 张自有图免生图直接送入 `auto_live_cli` + 1 张调用 `image-generator` 补拍 → 统一输出 3 对实况 |
| **5. 照片沉淀为新模板** | “`/autoPic` 把我刚发的这张工位图存成新模板” | Agent 视觉分析该照片的固定元素（桌面/电脑/光源）与可变规则（菜品/容器浮动），自动写入 `templates/<分类>/<id>/template.json` 与 `reference.jpg`，方便后续复用与 `git push` 同步 |

---

### 4.2 `pick_random.py`（动态扫描模板与分类专属灵感池引擎）

**零硬编码扩展原则**：Skill 与 `pick_random.py` 不写死任何分类和模板名称，每次调用都实时扫描 `templates/categories.json` 和各分类目录下的 `template.json`。只要往 `templates/` 新增分类或模板（无论通过对话、桌面端还是手动拷贝），Skill 无需修改代码即可立即识别使用。

为了保证每次一键随机出图**既不重复、贴合该分类场景、又符合小红书轻养生/减脂赛道真实感**：
1. **输入参数**：
   - `--category`：任意分类 ID（如 `dining`、`mirror_selfie`、后续新建的任意分类，或 `any`）
   - `--template`：可选指定模板 ID（不传则在该分类下随机）
   - `--count`：生成数量（默认 `1`，建议 `1–6`）
   - `--tag`：可选标签过滤（如 `食堂`、`工位`、`居家`、`单碗`、`热汤`、`通勤穿搭`）
2. **分类灵感池路由顺序**：
   - 优先读取 `templates/<category_id>/pool.json`（例如对镜自拍读 `mirror_selfie/pool.json`，饮食或新分类读各自 `pool.json`）；
   - 若该分类暂无 `pool.json`，回退使用 `template.json` 内置样本或 `templates/recipes_pool.json`（饮食类），保证新增任意分类也能立刻随机抽词。
3. **输出 JSON**：为每一项产出：
   - 选中的 `template_id`、`reference_image_path`、`aspect_ratio`（默认 `3:4`）
   - 组合好的生图 Prompt（自动合并 `lockedElements` + `variableRules` + `containerRule` + 抽中的食材/穿搭 + **iPhone 随手拍防塑料感约束**）
   - 智能推荐的实况动作（含汤/热锅优先 `steaming`，其余在 `handheld` / `focus_pull` / `zoom_in` / `sunlight` / `dolly_hold` 间轮换，避免同组笔记动作雷同）

---

### 4.3 内置 `image-generator` 调用规范

1. **参考图保真生图**：
   - 调用 `image-generator` 时，在 brief 中明确指定参考图绝对路径（例如 `templates/dining/home_slatted_table/reference.jpg`）、必须保留的桌面/托盘/墙面/抽纸盒/电脑边缘/光线角度，以及需要替换的菜品或穿搭。
   - **明确禁止项**：禁止精修商业棚拍光、禁止画面出现文字/水印/品牌 Logo、禁止畸形多双筷子或浮空碗。
2. **默认画幅**：竖屏 `3:4`（适配小红书主流首图比例）。
3. **对镜自拍专项约束（供后续加入模板时使用）**：
   - 保持镜子边框、背景房间布局、手持手机姿态合理自然；面部若需自然遮挡（手机遮半脸/对镜角度）则按模板锁定规则执行，不生成虚假畸变手指。

---

### 4.4 `auto_live_cli.swift`（无头实况渲染 CLI）

1. **零代码重复**：直接与现有的 `L10n.swift`、`ColorGrade.swift`、`ExportSettings.swift`、`ImageMotionTemplate.swift`、`VideoProcessor.swift`、`LivePhotoCreator.swift`、`ImageLiveRenderer.swift` 联合编译（或打包为缓存二进制 `/tmp/autolive_cli` 按源码时间戳增量重编，每次执行 < 1 秒启动）。
2. **CLI 参数设计**：
   ```bash
   autolive_cli \
     --input /path/to/generated.jpg \
     --motion handheld \
     --duration 2.5 \
     --preset xiaohongshu \
     --auto-enhance \
     --output-dir /Users/admin/Desktop/cxwPro/AutolivePhoto/output/2026-11-30 \
     --name canteen_01_handheld \
     --to-photos   # 可选：直接写入 macOS「照片」App
   ```
3. **输出与校验**：
   - 输出 `<name>.heic` + `<name>.mov`（符合 Apple Live Photo 配对 UUID `"17"` 与 `still-image-time`）。
   - 支持输出结构化 JSON 结果，供 Agent 核对分辨率（如 `720x964`）、时长（`≤ 2.8s`）和文件大小。

---

### 4.5 后续「对镜自拍」模板扩展设计

为迎接后续对镜自拍赛道扩展，Skill 架构提前预留：
1. **灵感池文件**：`templates/outfits_pool.json`（按季节/场景/身材管理阶段分类：如“早八通勤微宽松”、“健身房运动背心”、“居家舒适针织开衫”、“显瘦深色内搭”等）。
2. **对镜自拍专属实况动作扩展**：后续可在 `ImageMotionTemplate` 补充针对人像镜拍的轻量动效（如“镜前轻微呼吸摆拍”、“对镜手机对焦锁定”、“窗光侧脸微闪”），`auto_live_cli` 自动继承支持。

---

## 5. 交付与验收标准

### 5.1 交付清单
1. `.agents/skills/auto-pic/SKILL.md`（清晰触发条件与 6 步标准化执行流）
2. `.agents/skills/auto-pic/scripts/pick_random.py`（模板与食材/穿搭随机组合器）
3. `.agents/skills/auto-pic/scripts/auto_live_cli.swift`（复用 `LivePhotoMaker` 核心服务的无头实况渲染器）
4. `.agents/skills/auto-pic/scripts/install_global.sh`（跨工作区可选全局安装脚本）
5. `.agents/skills/auto-pic/references/prompt_templates.md`（餐饮/对镜自拍生图提示词规范与小红书合规词汇表）
6. `templates/outfits_pool.json`（初始空白或示例结构，随时可填）

### 5.2 验收场景（Done 的定义）
1. **指定生图转实况**：在对话框输入“`/autoPic` 用食堂黑盘模板，换成番茄滑蛋+清炒菠菜+糙米饭”，Agent 自动生成贴合图 1 背景的新图，并输出可导入 Apple Photos 的 `.heic + .mov`。
2. **一键随机盲盒**：输入“`/autoPic` 随机模板随机食材出 2 张减脂餐实况”，Agent 自动选不同模板与不同菜谱、错开动效生成 2 组实况照片。
3. **照片入库**：传入 1 张新照片要求“存为新模板”，能自动写入 `templates/` 并在下一轮 `/autoPic` 直接被抽到。
4. **跨机复用**：提交推送到 GitHub 后，另一台 Mac 执行 `git pull` 并打开 `AutolivePhoto` 工作区即可直接触发 `/autoPic`。
