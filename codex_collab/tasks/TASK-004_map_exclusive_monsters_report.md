# TASK-004 执行完成报告 (Codex)

- **执行状态** `VERIFIED`（Antigravity 已复核验收）
- **修改文件列表**
  - `tools/generate_placeholder_sprites.py` 生成 9 张专属怪双帧像素图、独立跳蛙双帧图和 3 张地砖。
  - `assets/sprites/` 新增 10 张 PNG 及对应 `.png.import`，并更新 `floor_tile.png`、`floor_outskirts.png`、`floor_lab.png`。
  - `scripts/core/GameCatalog.gd` 注册专属怪数值、子体及贴图，并为每张地图声明专属刷怪池与精英种类。
  - `scripts/core/SimWorld.gd` 实现刷怪权重、开门驻防、六种常规怪行为、三种精英技能与掉落。
  - `scripts/render/BattleStage3D.gd`、`scripts/ui/MinimapRadar.gd` 增加软泥子体、迫击炮、酸液、水母连线、电磁护盾和窃币提示的显示。
  - `scripts/Main.gd` 修正冒烟测试中锐雯护盾的等待窗口。
- **核心实现摘要**
  - 常规波次在 10% 进度后为本图两种专属怪留出 32% 权重。常规里程碑精英有 50% 概率使用本图种类，北翼和东翼分别新增两组、三组驻防。各图守门精英和禁区首领使用本图对应种类。
  - 仓库提供推土机正面减伤和冲锋、迫击炮越障预警，以及货运巨像三线裂地。黑市提供幽影绕后突刺、窃币逃跑和击杀回收，以及护卫统领护甲强化与召怪。实验室提供软泥裂变和酸液、水母回血加速，以及畸变母体的扇形喷酸与孵化。
  - 9 种专属怪与跳蛙共用 10 张独立贴图，微型软泥复用母体图并按 65% 缩放。两动画帧的实际像素数据均不同。生成器重跑前后，其他旧 PNG 的哈希一致。
  - 保留原 RNG 调用点及源码顺序。新增抽取和闪现方向只使用 `SimWorld.rng`。
- **与原方案差异 / 补充说明**
  - 窃币小鬼的基础 16 币与追杀额外 35 币使用固定面额，避免难度和档次倍率使实收金额偏离方案。
  - 锐雯护盾冒烟断言按实战剩余时长和衰减速率计算等待帧数，测试期间隔离受击触发的刷新。实际护盾机制保持原有计算。
- **自测命令与输出摘要**
  - 贴图生成、最终无头导入与标准冒烟均以退出码 `0` 完成。沙箱内首次导入的编辑器本地监听初始化报错，资源导入成功。接通所需本机权限后重跑导入，日志无 `ERROR:`。十套 PNG、导入元数据与引擎导入缓存逐一核验。

    ```bash
    python3 /home/mec/文档/lol_game/tools/generate_placeholder_sprites.py
    export XDG_DATA_HOME="$(mktemp -d)"
    export XDG_CONFIG_HOME="$(mktemp -d)"
    /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game --import
    timeout 25s /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game -- --profile smoketest --smoke-test
    ```

    ```text
    [SmokeTest v6] ALL SINGLEPLAYER & CO-OP SYSTEMS PASSED ZERO ERRORS!
    ```

  - 临时专项场景分别在无头、Wayland/OpenGL 窗口模式运行，均退出 `0`，无 `ERROR:`、脚本错误、解析错误或断言失败。窗口模式有桌面装饰与帧调度协议警告。验证 10 张贴图、11 个怪物渲染条目、3 张地砖、三图专属池与各精英技能。三图各 180 帧双端锁步，玩家、敌人、RNG 和锚点快照一致，合计 540 帧。
  - 在 TASK-004 代码上重跑 TASK-003 的三档边界、破门机关、跳板、终局支援和 180 帧双端测试，退出码为 `0`，无错误。两项临时专项场景已清理。
