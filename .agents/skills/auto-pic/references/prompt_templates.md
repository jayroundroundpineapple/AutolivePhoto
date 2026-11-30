# AutoPic 生图与小红书合规规范

## 1. 参考图编辑生图提示词准则（给 `image-generator`）

调用 `image-generator` 时，必须把参考图绝对路径放在指令开头，并包含以下要点：
1. **参考图保真**：要求保持参考图中除被替换主体外的全部环境细节（如桌面材质、黑托盘、笔记本边缘、纸巾盒、墙壁、镜框与室内光线方向、45° 或对镜角度）。
2. **真实手机质感**：`authentic casual iPhone smartphone snapshot, natural ambient indoor light, slight everyday texture imperfections, NOT glossy commercial studio food/fashion photography`。
3. **禁止元素**：`zero text overlays, zero watermarks, zero logos, realistic utensil/hand count (no extra chopsticks or floating bowls)`。
4. **容器浮动**：若模板 `allow_multi_container = true` 且用户/菜谱指定了“单碗”或“1 碗 1 锅”，明确告知模型本次保留几个容器及各自摆放位置。

## 2. 小红书内容合规避坑（轻养生 / 减脂 / 对镜打卡）

附带生成参考文案或推荐食谱时：
- **严禁词汇**：治病、治疗、根治、消炎药效、降三高、抗癌、防脱生发疗效、医药级功效等医疗宣称词。
- **推荐表达**：「具体人群 + 具体生活场景 + 饮食搭配记录」，例如：
  - `996 打工人食堂 211 搭配记录`
  - `大基数无痛减脂午餐抄作业`
  - `换季清淡少油一锅出晚餐`
  - `早八显瘦通勤对镜打卡`
