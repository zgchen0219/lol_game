# 🤝 Antigravity × Codex 协作交互协议 (`codex_collab`)

本目录专门用于 **Antigravity（方案设计 / 架构把关 / 验收复核）** 与 **Codex（代码落地执行 / 自测提交）** 之间的异步文件协作。
（目录内已放置 `.gdignore`，Godot 引擎与导出打包会自动忽略本目录，不产生任何资源导入干扰。）

---

## 一、 目录结构与文件约定

- `HANDOFF.md`：**当前活跃交接看板**（每次派单或交单都更新此文件的当前状态与指向路径，Codex 每次只需先读这一个入口文件即可）。
- `tasks/TASK-XXX_<slug>_plan.md`：由 **Antigravity** 编写的详细工程修改方案（含背景、精确文件路径、具体文案/代码规范、防踩坑红线、验收命令）。
- `tasks/TASK-XXX_<slug>_report.md`：由 **Codex** 在执行并跑通测试后编写的执行报告。

---

## 二、 标准流转状态机

1. **`PENDING_CODEX`（待 Codex 执行）**：Antigravity 写入 `TASK-XXX_*_plan.md`，并更新 `HANDOFF.md` 指向该方案。
2. **`DONE_BY_CODEX`（Codex 已完成待复核）**：Codex 按方案完成代码修改与自动化测试后，创建对应的 `TASK-XXX_*_report.md`，并将 `HANDOFF.md` 中的状态改为 `DONE_BY_CODEX`。
3. **`VERIFIED`（已验收归档）**：Antigravity 读取报告与代码 diff 进行复核验收，确认无误后标记 `VERIFIED`。

---

## 三、 工程全局红线（Codex 每次执行必读）

1. **联机帧同步确定性红线（最高优先级）**：
   - `scripts/core/SimWorld.gd` 运行在 1～4 人 WebSocket 锁步帧同步（Lockstep）架构下。
   - 除非方案明确要求修改模拟随机逻辑，**严禁在 `SimWorld.gd` 中新增、删除或打乱任何 `rng.randf()` / `rng.randi_range()` 调用顺序**，否则会导致多端状态分叉（Desync）！纯 UI 格式化计算不得调用 `rng`。
2. **Godot 4.7 GDScript 强类型语法红线**：
   - 严禁对强类型数组使用三元表达式初始化（例如 `var arr: Array[String] = ["a"] if cond else ["b"]` 在 Godot 4.7 会报 Parse Error），必须先 `var arr: Array[String] = []` 再在 `if/else` 中赋值或 `append`。
   - 从 `Dictionary` 取值做运算或赋值时，显式使用 `float(...)`、`int(...)`、`str(...)`、`bool(...)` 转换，避免 `Variant` 类型推断报错。
3. **测试存档隔离红线**：
   - 运行无头冒烟测试时，**必须带上 `-- --profile smoketest --smoke-test`**，严禁不带 `--profile smoketest` 直接跑 `--smoke-test`（否则会清理真实玩家的默认存档）。

---

## 四、 Codex 执行报告模板（`TASK-XXX_<slug>_report.md`）

Codex 完成任务后，请按以下格式写入报告文件：

```markdown
# TASK-XXX 执行完成报告 (Codex)

- **执行状态**: DONE_BY_CODEX
- **修改文件列表**:
  - `scripts/...`（简述改动点）
- **核心实现摘要**:
  - 逐条对应 Plan 中的任务完成情况
- **与原方案差异 / 补充说明**:
  - 如有因行号偏移或边界情况做的微调，在此注明；无则写“完全按方案执行”
- **自测命令与输出摘要**:
  - 粘贴冒烟测试命令退出码及关键输出
```
