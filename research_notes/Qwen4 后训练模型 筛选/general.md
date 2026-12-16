# Qwen4-35B-A3B：通用、中文、推理、指令与效率后训练模型筛选

> 检索快照：2026-12-15。仅查 `Qwen/Qwen4-35B-A3B` 同底座；未下载权重、未改动服务。代码/Agent 专向派生（如 LeanQwen、Pi-Hermes、Pi-LoRA）另由其他研究员负责，本轮只在重叠处提及。

## 哪些是真后训练，有哪些可靠对照与权重格式？

### Takeaway
真正可核查的后训练候选主要是 **Swift、ThinkingCap、ZhStyle-LoRA、AntiSlop-LoRA、Swiftfly 2.0**；它们均为同架构 35B-A3B 或只改 LoRA，重做同一 W4A16/g64 量化后单 token 计算量基本不变。`Unbound` 虽含 SFT/DPO，但起点直接编辑了拒答方向；`LPFchan`、`ECS` 等是闭式权重编辑而非训练，均不应算作纯粹后训练。

### Cited Findings
- 官方底座为已后训练的 Qwen4-35B-A3B（BF16 总计 56,823,261,808 参数；40 层，256 experts、8 routed+1 shared；原生 1M 上下文，MTP 1 层）；因此任何同结构微调不做结构加速、保持 3B 激活/ token 的推理形态 — [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B)。
- 检索方法：用 HF 官方 API 搜索 ID `Qwen4-35B-A3B`、`Qwen4-35B` 等并分页，本地去重得到约 4,069 个相关仓库；另查 `base_model:finetune/adapter/quantized/merge:Qwen/Qwen4-35B-A3B` 的按下载量首 100 条。API ID 搜索只匹配元数据/名称，`base_model_relation` 也会漏标或误标（例如 LPFchan 无 relation，Swiftfly 标成 quantized 但实际有 LoRA），故结合模型卡核验 — [HF Models API](https://huggingface.co/api/models?search=Qwen4-35B-A3B) — **局限：非 Hub 全量目录；按下载排序只覆盖可见头部。**
- **Swift（首选综合）**：`base_model_relation: finetune`；完整 BF16 33 个 safetensors，总计 56,823,261,808 参数，带视觉与底座 MTP head；训练方法为 contextual on-policy distillation + adaptive entropy-sparing（卡片引用 arXiv:2608.07935、2611.11901），非量化/模板修改 — [ukisai/Swift-Qwen4-35B-A3B](https://huggingface.co/ukisai/Swift-Qwen4-35B-A3B)。
- **ThinkingCap**：`finetune`，完整 BF16 同参数量检查点、带 12 月 MTP head；卡片未公开详细训练算法，但发布完整基准与多 seed 区间 — [bottlecapai/ThinkingCap-Qwen4-35B-A3B](https://huggingface.co/bottlecapai/ThinkingCap-Qwen4-35B-A3B)；[API 元数据](https://huggingface.co/api/models/bottlecapai/ThinkingCap-Qwen4-35B-A3B)。
- **ZhStyle-LoRA**：真实 SFT/NoRA 适配器（约 40.8M 可训练参数，230 个矩阵：shared expert、QSA、GDN、router；routed experts/lm_head/embeddings/vision/MTP 未动）；主推 `sft_B_maskthink_nora/checkpoint-57`，1,270 条中文中心样本约 3.83M tokens；另有 363 pair 的 Anchored RPO 实验适配器。`base_model` 标为 `Qwen/Qwen4-35B-A3B-FP8`（adapter），不是 BF16 直接训练/验证 — [komeijishiki/Qwen4-35B-A3B-ZhStyle-LoRA](https://huggingface.co/komeijishiki/Qwen4-35B-A3B-ZhStyle-LoRA)。
- **AntiSlop LoRA v2**：真实 DPOP（λ=5.0、answer-only loss masking、SFT anchors），只更新第 12–39 层 `shared_expert`（r=32, alpha=64, 84 模块），有 PEFT safetensors 与 26.3 MiB GGUF LoRA；训练集 606 DPO pairs、72 val pairs、353 SFT anchors — [Sypher760/Qwen4-35B-A3B-AntiSlop-LoRA](https://huggingface.co/Sypher760/Qwen4-35B-A3B-AntiSlop-LoRA)。
- **Swiftfly 2.0**：真 RL/DPO 的 dense-trunk LoRA（r=16，约 85MB），从 672 个数学/科学/代码题采 3,840 条 on-policy rollout；公开 LoRA、GGUF 和按其推理轨迹整理的 DFlash2 drafter，但**没有公开完整 BF16 权重**，评测在 `UD-IQ3_S` quant 上；训练/评测对象偏数学科学推理 — [Safasfly/Swiftfly-2.0-Qwen4-35B-A3B](https://huggingface.co/Safasfly/Swiftfly-2.0-Qwen4-35B-A3B)。
- **Unbound 1.4（混合，非纯后训练）**：1.0 直接编辑掉拒答方向（卡与适配器仓库均标 abliterated/uncensored）；1.1–1.4 又做 preference training/SFT-DPO，提供完整 BF16 与适配器工具；其拒答去除违反本轮“非训练方向编辑”排除条件，只能算混合改造 — [nokeepai/Qwen4-35B-A3B-Unbound](https://huggingface.co/nokeepai/Qwen4-35B-A3B-Unbound)；[Unbound-LoRA](https://huggingface.co/nokeepai/Qwen4-35B-A3B-Unbound-LoRA)。
- **LPFchan Multilingual-Fix** 明示“No training required”，只用 Ridge regression 在 `output.weight` 求 37 个语言检测方向，非后训练 — [LPFchan/Qwen4-35B-A3B-Multilingual-Fix-LoRA](https://huggingface.co/LPFchan/Qwen4-35B-A3B-Multilingual-Fix-LoRA)。
- **ECS Multilingual-Enhanced** 明示“No gradient training, SFT or RL was used”，是闭式 lm_head/GDN/专家方向编辑，另有额外循环 4 层改变计算的 Looped 版，不满足同速/纯后训练 — [ECS/Qwen4-35B-A3B-Multilingual-Enhanced](https://huggingface.co/ECS/Qwen4-35B-A3B-Multilingual-Enhanced)。
- **huihui ZhStyle-MLFix-Merged** 是 ZhStyle 与 LPFchan（闭式编辑）合并；虽提供 BF16 全权重，但含非训练方向编辑且只动 lm_head/attention/shared expert，不建议算纯后训练主选 — [huihui-ai/Huihui-Qwen4-35B-A3B-ZhStyle-MLFix-Merged](https://huggingface.co/huihui-ai/Huihui-Qwen4-35B-A3B-ZhStyle-MLFix-Merged)。
- **其他排除**：Gryphe StyleTune 的 base 是 `OpenUncensored/Qwen4-35B-A3B-Uncensored` 而非官方底座，且偏 RP/风格；其余大量 GGUF/Basalt/Strata/NVFP4/FP8 为量化或推理格式，abliterated/Heretic/uncensored/RP/steered 非训练编辑，不在本轮。
- 权重/复用注意：Swift、ThinkingCap 的 BF16 参数总量与底座一致，可直接进入现有 AutoRound GPTQ 流程；ZhStyle 和 AntiSlop 需先合并 LoRA 再量化。Swiftfly 也可把公开 LoRA 合入 BF16 底座后再量化，但公开仓库未放合并 BF16 检查点 — [Swiftfly 文件](https://huggingface.co/Safasfly/Swiftfly-2.0-Qwen4-35B-A3B/tree/main/lora)。

### Inferences
- 若严格以“必须是梯度训练/RL 产物、非只量化/模板/方向编辑、同架构可重做 W4A16”筛，主名单应收敛到 Swift、ThinkingCap、ZhStyle-LoRA、AntiSlop、Swiftfly 2.0；Swift 与 ThinkingCap 最接近可直接替换的完整 BF16 检查点。
- Swift 的架构、视觉与 MTP 均保留，但它的改动覆盖 routed MoE/attention，不能仅凭“同参数结构”保证现有 DFlash2 acceptance 不下降；ThinkingCap、Swiftfly 同理，均须实测。
- ZhStyle 与 AntiSlop 是较小改动面（不改 routed experts 或只改 shared experts），更可能保持推理性能/DFlash2 行为，但能力提升也更窄；其中 AntiSlop 是唯一在卡片上明确报告 DFlash2 acceptance 0pp 变化的候选（测试平台为 Basalt/NVFP4，不是 B70 W4A16）。

### Gaps
- 未见任何候选发布 **Intel B70、W4A16 g64 AutoRound GPTQ、现有 RadixArk DFlash2** 组合下的精度、draft acceptance 或吞吐；需在本地合并/重做量化后实测。
- 除模型卡作者自测外，未找到独立复现或第三方 leaderboard 对照；尤其 Swift/ThinkingCap 的加速指标未在相同本地硬件、相同量化与相同 DFlash2 下比较。
- HF API 元数据存在漏标/标签矛盾，本报告已按模型卡纠正；但无法穷尽 4,000+ 个低可见度仓库中所有私有/小规模真实 SFT。

## 优先推荐哪些，什么情况下？

### Takeaway
综合通用、中文、推理、指令与效率，**第一优先 `ukisai/Swift-Qwen4-35B-A3B`**；追求纯吞吐/思考 token 削减选 `bottlecapai/ThinkingCap-Qwen4-35B-A3B`；中文写作/格式专项选 `komeijishiki/Qwen4-35B-A3B-ZhStyle-LoRA`；要求 DFlash2 接受率严格不变、只要指令/格式改善选 `Sypher760/Qwen4-35B-A3B-AntiSlop-LoRA` v2；数学/科学推理效率专项再看 `Safasfly/Swiftfly-2.0-Qwen4-35B-A3B`。Unbound 因混合非训练拒答移除，不作严格主推。

### Cited Findings
1. **`ukisai/Swift-Qwen4-35B-A3B`（首选：通用 + 中文 + 推理 + 指令 + 效率）**
   - 5-seed 对照（同 BF16 底座）：C-Eval 91.77→92.20%（+0.43pp），同时 mean tokens 803→579（−27.9%，median −21.4%）；IFBench 43.80→44.60%（+0.80pp），tokens −38.5%；GPQA-Diamond 87.07→87.17%，tokens −26.0%；MMLU-Pro 84.91→84.48%（−0.43pp），tokens −32.9%；AIME 2026 94.00→95.33%（+1.33pp），tokens −30.6% — [Swift 模型卡](https://huggingface.co/ukisai/Swift-Qwen4-35B-A3B)。
   - 对编码/Agent 也有报道的明显增益（Terminal-Bench 2.1 70.11→~77.12%、LiveCodeBench 65.03→72.16%，tokens −48.2%/−40.5%），但这部分应由代码/Agent 研究员独立判断；通用/中文/推理结论以表中 GPQA/MMLU-Pro/C-Eval/IFBench/AIME 为主 — [Swift 模型卡](https://huggingface.co/ukisai/Swift-Qwen4-35B-A3B)。
   - 作者 5-seed GPQA xhigh 量化对照：BF16 87.17%、GGUF Q8_0 85.96%、Q4_K_M 83.94%；提示重做 4-bit 量化后需重新验收，不能把 BF16 分数直接迁移到 B70 — [Swift 模型卡量化表](https://huggingface.co/ukisai/Swift-Qwen4-35B-A3B)。
   - 附带完整视觉权重与底座 MTP head，可自行做 AutoRound；不含“已验证你现有 DFlash2 的接受率”声明 — [Swift 模型卡](https://huggingface.co/ukisai/Swift-Qwen4-35B-A3B)。

2. **`bottlecapai/ThinkingCap-Qwen4-35B-A3B`（吞吐优先）**
   - 7 项完整基准 macro accuracy 77.94→76.70%（−1.25pp），mean output tokens 49,547→35,161（−28.9%，逐项 18.7%–47.4%）；tau² 82.30→82.40 且 tokens −18.7%，Terminal-Bench 84.83→84.55 且 −38.1%；但 GPQA −2.77pp、DeepSWE −6.86pp（59.07→52.21），SWE-bench Pro +1.96pp（方差很大）— [ThinkingCap 模型卡](https://huggingface.co/bottlecapai/ThinkingCap-Qwen4-35B-A3B)。
   - 全 BF16、同 56.8B 参数、带更新 MTP head；作者报告 MTP-3 在 GPQA 上平均接受 2.55 token/step；若重点是数学推理/知识准确率不应优先于 Swift — [ThinkingCap 模型卡](https://huggingface.co/bottlecapai/ThinkingCap-Qwen4-35B-A3B)。
   - 未给中文专项基准；中文场景证据弱于 Swift。

3. **`komeijishiki/Qwen4-35B-A3B-ZhStyle-LoRA`（中文写作/格式专项，非通用能力模型）**
   - 1,270 条中文中心 SFT（写作/聊天 387、社会历史 223、段落格式 160、代码 274、工具 92、常识/反谄媚 135），推荐 root `sft_B_maskthink_nora/checkpoint-57`；44 题盲测最佳、无截断，thinking token 被 loss mask 以保持原推理；1.0 epoch 有重复到 16K 上限问题 — [ZhStyle 模型卡](https://huggingface.co/komeijishiki/Qwen4-35B-A3B-ZhStyle-LoRA)。
   - 适配器以 FP8 底座为 base；BF16 下是否等價、合并到 Swift/其他微调是否兼容未验证；若重做 W4A16 需先合并并复测通用能力，且没有 MMLU/C-Eval 等通用 benchmark — [ZhStyle 模型卡](https://huggingface.co/komeijishiki/Qwen4-35B-A3B-ZhStyle-LoRA)。
   - 中文写作用可由“Swift 主模型 + 先独立评估 ZhStyle 合并/多 LoRA”考虑；目前不应直接将两者叠加当作已验证方案。

4. **`Sypher760/Qwen4-35B-A3B-AntiSlop-LoRA` v2（严格保 DFlash2/指令格式）**
   - 1,306 held-out：格式总通过 54.3→96.2%，required format 87.5→97.5%，mean prose 长度基本不变（787.9→789.0 词），GSM8K 98.5→99.0%，MATH raw 84.5→85.0%；coding raw −3.3pp / clean −2.5pp（Holm p=0.47/0.96），并非全面能力提升 — [AntiSlop 模型卡](https://huggingface.co/Sypher760/Qwen4-35B-A3B-AntiSlop-LoRA)。
   - Basalt/NVFP4 上 DFlash2 acceptance writing/core 均维持 64%/87%（0pp），decode 91.4→108.8 与 128.4→130.0 t/s；这是因为只改 shared expert、保留 attention 与 native think trace，速度证据最贴近“基本等速”要求，但仍不是 B70 W4A16 实测 — [AntiSlop 模型卡](https://huggingface.co/Sypher760/Qwen4-35B-A3B-AntiSlop-LoRA)。

5. **`Safasfly/Swiftfly-2.0-Qwen4-35B-A3B`（推理 token 效率专项）**
   - 作者在 `UD-IQ3_S` 上 858/868 评测：ALL-408 high 70.8→75.7%（+4.9pp）且 mean tokens 2,659→2,180（−18.0%）；GPQA 73.2→78.8%（+5.6pp，tokens −26.3%）；AIME 2024 76.7→80.0%、AIME 2025 66.7→70.0%；但 AIME 各仅 30 题、LiveCodeBench 50 题、无中文基准，且为作者自建 grader 与自有量化 — [Swiftfly 2.0 模型卡](https://huggingface.co/Safasfly/Swiftfly-2.0-Qwen4-35B-A3B)。
   - 只公开 LoRA/GGUF/DFlash2 pack，无合并 BF16；需要自行把 LoRA 合入官方 BF16 再 AutoRound，且若要保留 DFlash2 加速，应使用其按新轨迹整理的 drafter 或重新评估现有 drafter — [Swiftfly 2.0 仓库](https://huggingface.co/Safasfly/Swiftfly-2.0-Qwen4-35B-A3B)。

6. **`MubitLabs/Mubit-Qwen4-35B-A3B-FastThink-CoT`（观察名单，置信度低）**
   - BF16 检查点宣称在 `reasoning_effort=high` 下自动跳过简单题思考，easy token 1,782→357（−79.97%），整体 mixed 120 题 token −11.82%，accuracy 94.2→93.3%；但仅 120+64 题自测，卡片没有解释训练方法/数据，证据远弱于 Swift/ThinkingCap — [Mubit FastThink-CoT](https://huggingface.co/MubitLabs/Mubit-Qwen4-35B-A3B-FastThink-CoT)。

7. **`nokeepai/Qwen4-35B-A3B-Unbound` 1.4（条件备选，非纯训练）**
   - 通用/语言/工具结果亮眼：MMLU 216/300→244/300（72.0→81.3%）、BFCL 88→94/100、17 语言语言泄漏 136→18/408、RULER 32K 40→40；保留视觉与 MTP，BF16 可用 — [Unbound 模型卡](https://huggingface.co/nokeepai/Qwen4-35B-A3B-Unbound)。
   - 但 1.0 直接权重编辑去拒答，后续才加入偏好训练；若合规/安全过滤器不可移除或要求严格“纯后训练”，应排除。另其 benchmark 多为自建，MMLU 小样本 300 题，不能与 Swift 的 C-Eval/IFBench 直接横比 — [Unbound 模型卡](https://huggingface.co/nokeepai/Qwen4-35B-A3B-Unbound)。

### Inferences
- **最值得先试**：Swift（先合入/直接取 BF16→AutoRound W4A16 g64→评测 C-Eval/GPQA/IFBench + DFlash2 acceptance）。它在同一张表里同时给出中文、通用推理、指令和 token 节省证据，且完整权重/架构最便于本地复制现有流程。
- 若本地现有 DFlash2 接受率对任何主干变动都敏感，则退而求其次选 **AntiSlop v2** 或只做小范围 shared-expert LoRA；Swift 若出现 acceptance 下降，token 减少 26–38% 通常仍可能抵消部分端到端时延，但需要以你 B70 的 tokens/s 和 wall-clock 实测判定。
- **中文写作优先**而非通用问答时，才把 ZhStyle-LoRA 放进主候选；若先上 Swift，可用 Swift 的 C-Eval 增益作为中文通用表现，不要同时假设 ZhStyle 的 FP8 适配器在 Swift 上无损。
- **不要选**：`LPFchan`/`ECS`/huihui-MLFix-Merged 中依赖闭式方向编辑的部分；Unbound 若严格排除拒答方向编辑；总量化/模板/abliterated/角色扮演仓库。`LeanQwen`/`Pi-Hermes`/`Pi-LoRA` 属代码-Agent 专向，本轮不纳入最终通用推荐。

### Gaps
- 所有数字均为模型作者自报；不存在同时覆盖 Swift/ThinkingCap/ZhStyle/AntiSlop 在 **同一 B70 W4A16 g64 AutoRound + DFlash2** 下的统一横向评测。
- Swift 的 GGUF Q4_K_M 已显示 GPQA 相对 BF16 −3.2pp，改用 AutoRound W4A16 后的实际降幅、视觉塔是否需保留、DFlash2 acceptance 变化均未知。
- ZhStyle 缺通用能力/中文公开基准，且只在 FP8 底座训练验证；AntiSlop 的指令/格式提升不是通用知识提升，编码略降；Swiftfly 是作者自建 grader/量化、数学样本小。
- 未发现独立第三方对 Qwen4 中文后训练的可靠复现；若报告需要进一步结论，需本地实测量化后模型和 drafter 而非继续依赖 HF 搜索。

## 排除项、局限与检索缺口

### Takeaway
本轮“可见的真实后训练”很丰富，但绝大多数高下载仓库是量化、abliterated、角色扮演或闭式语言修补；真正同底座且同时有通用/中文/推理/指令证据的只有少数几个完整 BF16 或 LoRA 项目，且都缺 B70/DFlash2 本地证据。

### Cited Findings
- 排除纯量化/格式类：Basalt、Strata、GSQ-RCO、NVFP4、FP8、GGUF、MLX、NInfer 等仅改权重格式或推理内核，不算后训练 — [官方 Qwen4-35B-A3B 文件树/生态](https://huggingface.co/Qwen/Qwen4-35B-A3B)。
- 排除闭式非训练方向编辑：LPFchan（Ridge regression LM head）[链接](https://huggingface.co/LPFchan/Qwen4-35B-A3B-Multilingual-Fix-LoRA)；ECS（无梯度闭式编辑，Looped 还增 4 层）[链接](https://huggingface.co/ECS/Qwen4-35B-A3B-Multilingual-Enhanced)；Steering matrix/abliterated/Heretic/uncensored-RP 等非本轮训练目标。
- 排除非直系基座/风格化：Gryphe StyleTune 基于 OpenUncensored，不是官方底座直辖 — [Gryphe StyleTune](https://huggingface.co/Gryphe/Qwen4-35B-A3B-StyleTune)。
- 排除/移交其他研究员：`headroomlabs/LeanQwen-35B-A3B-GGUF`（coder-agent rank-16 LoRA，合并后仅 GGUF）[链接](https://huggingface.co/headroomlabs/LeanQwen-35B-A3B-GGUF)；`dymoo/...Pi-Hermes-Concise-LoRA`（agentic/tool/code QLoRA+DPO）[链接](https://huggingface.co/dymoo/Qwen4-35B-A3B-Pi-Hermes-Concise-LoRA)；`AtomicChat/Qwen4-35B-A3B-Pi-LoRA`（harness RL 适配器）[链接](https://huggingface.co/AtomicChat/Qwen4-35B-A3B-Pi-LoRA)。这些在代码/Agent 方向另有报告，避免重复计入通用榜单。
- 检索局限：HF search API 的 `search` 只覆盖名称/标签，不含 README 全文；model cards 的 `base_model` 字段并不一致（ZhStyle 指向 FP8 变体，Swiftfly 仅标 quantized，LPFchan 在 adapter 查询下可见但 relation 为空），因此只能基于已见 4,069 个 ID 与模型卡正面证据筛选，不能断言不存在更低可见度候选 — [HF API 行为说明/查询入口](https://huggingface.co/docs/hub/api)。

### Inferences
- 本轮没有把“更高下载量”当作“更好后训练”：Swift/ThinkingCap 分别是完整 BF16 中证据最强的一手候选，但下载/点赞远低于量化包和 Uncensored 包，符合量化/修改分发放大的生态规律。
- 对于“等速”条件，模型架构和权重形状相同只能保证同量化后的理论算力相同；实际吞吐要通过 DFlash2 acceptance 与实测 tokens/s 验收，尤其 Swift/ThinkingCap 这样改动主干的检查点。

### Gaps
- 没有找到任何候选在 Intel B70（W4A16 g64 AutoRound GPTQ）上发布的 benchmark、DFlash2 acceptance、VRAM/带宽占用；也没有找到公开的独立第三方中文/推理统一横评。
- 未测试权重兼容性：Swift 的视觉权重重做 AutoRound 是否与现有 DFlash2/服务堆栈兼容、ZhStyle 的 FP8-base LoRA 能否无损用于 BF16/量化、Swiftfly 的 LoRA 与现有 DFlash2 drafter 是否兼容，均需本地验证。
- `Mubit FastThink-CoT` 训练方法不透明；`ThinkingCap` 未公开训练细节；两者均无法从模型卡核对训练数据是否含评测污染。
