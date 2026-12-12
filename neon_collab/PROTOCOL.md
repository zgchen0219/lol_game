# 🤝 Antigravity × Neon 协作交互协议 (`neon_collab`)

本目录专门用于 **Antigravity（方案设计 / 架构把关 / 验收复核）** 与 **Neon（代码落地执行 / 自测提交）** 之间的异步文件协作。
（目录内已放置 `.gdignore`，Godot 引擎与导出打包会自动忽略本目录，不产生任何资源导入干扰。）

---

## 一、 目录结构与文件约定

- `HANDOFF.md`：**当前活跃交接看板**（每次派单或交单都更新此文件的当前状态与指向路径，Neon 每次只需先读这一个入口文件即可）。
- `tasks/TASK-XXX_<slug>_plan.md`：由 **Antigravity** 编写的详细工程修改方案（含背景、精确文件路径与行号、字段协议、防踩坑红线、验收命令）。
- `tasks/TASK-XXX_<slug>_report.md`：由 **Neon** 在执行并跑通测试后编写的执行报告。

---

## 二、 标准流转状态机

1. **`PENDING_NEON`（待 Neon 执行）**：Antigravity 写入 `TASK-XXX_*_plan.md`，并更新 `HANDOFF.md` 指向该方案。
2. **`DONE_BY_NEON`（Neon 已完成待复核）**：Neon 按方案完成代码修改与自动化测试后，创建对应的 `TASK-XXX_*_report.md`，并将 `HANDOFF.md` 中的状态改为 `DONE_BY_NEON`。
3. **`VERIFIED`（已验收归档）**：Antigravity 读取报告与代码 diff 进行复核验收，确认无误后标记 `VERIFIED`。

---

## 三、 Neon 执行报告模板（`TASK-XXX_<slug>_report.md`）

Neon 完成任务后，请按以下格式写入报告文件：

```markdown
# TASK-XXX 执行完成报告 (Neon)

- **执行状态**: DONE_BY_NEON
- **修改文件列表**:
  - `scripts/...`（简述改动点）
- **核心实现摘要**:
  - 逐条对应 Plan 中的任务完成情况
- **与原方案差异 / 补充说明**:
  - 如有因行号偏移或边界情况做的微调，在此注明；无则写“完全按方案执行”
- **自测命令与输出摘要**:
  - 粘贴冒烟测试命令退出码及关键输出
```
