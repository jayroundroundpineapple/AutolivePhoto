---
name: auto-pic
description: >-
  Generate realistic Xiaohongshu-ready photos from scene templates or custom user copy (supporting one-click random templates, meals, or outfits, as well as user-provided photos) and convert them into Apple Live Photos (.heic + .mov) or save directly to macOS Photos. Use when the user invokes /autoPic, /auto-pic, or asks in chat to generate images and automatically turn them into Live Photos.
---

# AutoPic (`auto-pic`) — 对话一键生图转实况

## 🔴 硬性约束：生成媒体绝不进 Git

- **禁止**把任何生成/中间图片、`.heic`、`.mov`、`.mp4` 提交或推送到仓库。这些文件体积巨大，会让仓库膨胀失控。
- **禁止**在本 Skill 的任何步骤中执行 `git add` / `git commit` / `git push`（用户明确要求同步模板库时除外，且必须逐文件确认只含 `templates/` 下的参考图与配置）。
- WorkBuddy 的 `ImageGen` 默认输出目录是工作区根下的 `generated-images/`，**该目录不是天然被忽略的**。调用时**必须显式传入** `output_dir`，指向 `<REPO_ROOT>/input/autopic_<日期>/`（已被 `.gitignore` 忽略）或仓库外的临时目录，绝不依赖默认值。
- 转实况的输出目录固定使用 `<REPO_ROOT>/output/autopic_<日期>/`（已被 `.gitignore` 忽略）。
- 若发现 `git status` 中出现任何 `generated-images/`、`.jpg`、`.png`、`.heic`、`.mov` 等未跟踪媒体，先确认它属于 `templates/` 参考图（有意入库）还是生成物；生成物一律排除，**不要使用 `git add .` / `git add -A`**。

无需配置外部生图 API Key：直接利用对话内置 `image-generator` 基于仓库 `templates/` 生成贴近真实手机随手拍的图片，再调用本地 Swift CLI 复用 `LivePhotoMaker` 核心渲染与封装管线，自动产出符合小红书规范的 Apple Live Photo（`.heic` + `.mov`）。

## 仓库路径约定

定位到包含 `templates/` 的仓库根目录 `<REPO_ROOT>`。当前仓库一般就是工作区根目录；若不确定，从本 `SKILL.md` 所在目录上溯 3 级即可（无论从 `.agents/skills/auto-pic/` 还是 WorkBuddy 的 `.workbuddy/skills/auto-pic/` 进入，层级深度相同）。所有脚本路径统一使用 `<REPO_ROOT>/.agents/skills/auto-pic/scripts/...`。

## 工作流与 5 种触发模式

### 1. 读取需求并调度 `pick_random.py`

根据用户话术判定模式，先调用 [pick_random.py](scripts/pick_random.py) 获取动态扫描后的模板与组合（不要写死模板列表或菜单）：

- **查看现有分类与模板**：
  ```bash
  python3 "<REPO_ROOT>/.agents/skills/auto-pic/scripts/pick_random.py" --list
  ```
- **模式 A（指定文案/菜谱 + 指定模板）**：
  ```bash
  python3 "<REPO_ROOT>/.agents/skills/auto-pic/scripts/pick_random.py" \
    --template "<模板id或关键词>" \
    --custom-prompt "<用户描述的菜式或穿搭变化>" \
    --count 1
  ```
- **模式 B（一键全随机：随机模板 + 随机食材 / 随机穿搭）**：
  ```bash
  python3 "<REPO_ROOT>/.agents/skills/auto-pic/scripts/pick_random.py" \
    --category "<dining | mirror_selfie | any>" \
    --count "<用户指定张数，默认 1>"
  ```
  可附加 `--tag "<食堂|工位|居家|热汤|单碗|通勤...>"` 进一步收窄场景。
- **模式 C（用户自带图片 / 混合模式）**：
  - 用户直接发送的本地图片无需生图，可直接记录路径进入第 3 步；若同时要求“再按模板补几张”，对补充部分执行模式 A/B 生成。
- **模式 D（用户发照片要求存为新模板）**：
  - 用户上传图片并说“把这张存成模板 / 新建某某分类模板”时：
    1. 仔细查看用户上传图片，提取 `lockedElements`（固定背景/桌面/镜子/托盘/光线角度）、`variableRules`（可替换菜式或穿搭、微调摆放）、`containerRule`（及是否允许容器数量 `1–2` 浮动）与最合适的 `preferredMotionTemplate`。
    2. 调用 [save_template.py](scripts/save_template.py) 入库到 `templates/<category_id>/<template_id>/`，如是新分类会自动注册到 `templates/categories.json` 并可顺手补几条专属灵感词条到 `templates/<category_id>/pool.json`。
    3. 向用户确认新模板已入库，提示随时可以 `git push` 同步到另一台电脑。

### 2. 生图（按当前宿主选择调用方式）

阅读 [prompt_templates.md](references/prompt_templates.md) 确保遵守真实手机拍质感与小红书合规规范。

对 `pick_random.py` 返回的每一条待生图任务：

**A. WorkBuddy 宿主（`/auto-pic` 在 WorkBuddy 中触发时）**
- 先用 `ToolSearch(tool_names=["ImageGen"])` 加载工具 schema，再通过 `DeferExecuteTool` 调用 `ImageGen`。**调用前必须先告知用户生图会额外消耗积分（单张约 5–10 credits），获得继续确认后再执行。**
- 关键参数：
  - `image1`：模板参考图的绝对路径（来自 `pick_random.py` 返回的任务），走图生图局部编辑，严格保留参考图背景、桌面/托盘/镜面、周围物体、镜头角度与真实室内光线。
  - `input_fidelity`: `high`（尽量贴近原图，只替换菜式/穿搭等可变部分）。
  - `size`: `1024x1536`（约 3:4 竖版，符合小红书规格）。
  - `quality`: `high`；`prompt`：由 `image_generator_brief` 展开的完整描述。
  - `output_dir`: **必填**，设为 `<REPO_ROOT>/input/autopic_$(date +%Y%m%d)/`（已忽略）或仓库外临时目录；绝不省略，否则图片会落到工作区根 `generated-images/` 并可能被误提交。
- 强调：保持 iPhone 日常随手拍质感，不要商业棚拍光、不要画面中出现文字/水印/多余畸变餐具或手指。
- 多张任务可并发调用 `DeferExecuteTool`；记录每张返回图片的绝对路径。

**B. Antigravity 宿主（子代理生图）**
- 使用 `invoke_subagent` 调用 `image-generator`（多个任务可并发调用）：
  - 在 `Prompt` 中明确提供：`reference_image_path` 绝对路径（要求以该参考图为底图做局部替换编辑，严格保留参考图中的背景、桌面/托盘/镜面、周围物体、镜头角度与真实室内光线）、`image_generator_brief` 以及 `aspect_ratio`（通常为 `3:4`）。
  - 强调：保持 iPhone 日常随手拍质感，不要商业棚拍光、不要画面中出现文字/水印/多余畸变餐具或手指。
- 等待 `image-generator` 返回生成后的图片文件绝对路径。

**C. Gemini 对话宿主（内置生图工具）**
- 先查看模板参考图（`reference_image_path`），准确提取固定桌面/托盘/镜面、周围物品、机位角度与室内自然光质感。
- 直接调用内置生图工具（`aspect_ratio: "3:4"`），结合 `image_generator_brief` 生成贴近参考图环境与 iPhone 随手拍质感的新图片（无文字、无水印、无商业棚拍光、餐具和手部自然）。
- 在对话中直接展示生成图供用户确认或保存；如需继续转实况，可让用户保存图片到 `<REPO_ROOT>/input/autopic_<日期>/` 后进入第 3 步。

### 3. 调用 `run_auto_live.sh` 一键转为实况照片

将生成好的图片路径（以及用户自带图片路径，如有）组装成 JSON 任务文件或命令行参数，调用 [run_auto_live.sh](scripts/run_auto_live.sh)：

- **单张直接转换**：
  ```bash
  "<REPO_ROOT>/.agents/skills/auto-pic/scripts/run_auto_live.sh" \
    --input "/path/to/image.jpg" \
    --motion "handheld" \
    --duration 2.5 \
    --preset xiaohongshu \
    --auto-enhance \
    --output-dir "<REPO_ROOT>/output/autopic_$(date +%Y%m%d)" \
    --name "<suggested_output_name>"
  ```
- **多张批量转换（推荐 `--batch-json`）**：
  将多条任务写入临时 JSON 数组 `[{"input": "...", "motion": "handheld", "name": "...", "auto_enhance": true}]`，一次调用完成全部封装：
  ```bash
  "<REPO_ROOT>/.agents/skills/auto-pic/scripts/run_auto_live.sh" \
    --batch-json "/path/to/jobs.json" \
    --duration 2.5 \
    --preset xiaohongshu \
    --output-dir "<REPO_ROOT>/output/autopic_$(date +%Y%m%d)"
  ```
- 如果用户明确要求**直接存入系统「照片」App**，额外加上 `--to-photos` 参数（首次运行可能需要授予终端/辅助程序访问「照片」权限）。
- 支持的 `--motion`：`handheld`、`focus_pull`、`steaming`、`zoom_in`、`sunlight`、`dolly_hold`。
- **输出格式（固定标准）**：默认直接生成苹果原生 **`.pvt` 实况包**（内含带全新 UUID 与 EXIF 时间戳的 `.jpg`、带 `mebx` 定时元数据轨道的 `.mov` 以及 `metadata.plist`），在访达中可直接右键隔空投送到 iPhone 识别为实况照片，无需再手动成对拖进「照片」App。
- **沙盒环境兜底**：若宿主沙盒禁用了 macOS Metal / VideoToolbox 硬件编码导致 `run_auto_live.sh` 报 `Failed to render video frame` 或 `Cannot Encode`，不要重复重试；直接提供完整的单行命令让用户在本机终端执行即可生成 `.pvt` 实况包。

### 4. 检查输出并回复用户

- 抽检生成的静态图效果：WorkBuddy 用 `ViewImage`（Antigravity 用 `read_file`），确认没有明显穿帮、畸形筷子/手指、假字水印；若明显失真则重跑该张生图任务再转实况。
- 核对 `run_auto_live.sh` 返回的 JSON 结果，确认 `.pvt` 实况包（内含 `.jpg` + `.mov` + `metadata.plist`）已生成（`2.5s ≤ 2.8s`、H.264 720p）。
- 向用户展示：
  1. 用了哪套场景模板、抽中/搭配了什么内容、匹配了什么实况动效；
  2. 生成的 `.pvt` 实况包路径链接（提示可直接从访达右键隔空投送到 iPhone 即显示实况）；
  3. 顺带附 1–2 条小红书风格的无违规词参考标题/正文标签。

## 跨电脑安装提示

若在新电脑上未打开 `AutolivePhoto` 工作区也想全局使用 `/auto-pic`，执行一次：
```bash
"<REPO_ROOT>/.agents/skills/auto-pic/scripts/install_global.sh"
```
