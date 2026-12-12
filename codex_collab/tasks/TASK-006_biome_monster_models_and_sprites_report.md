# TASK-006 执行完成报告 (Codex)

- **执行状态** `DONE_BY_CODEX`
- **修改文件列表**
  - `tools/generate_placeholder_sprites.py` 增加程序化像素轮廓、分级明暗、玻璃和能量高光及双帧姿态。
  - `assets/sprites/` 新增 15 张三图常规怪双帧图及对应 `.png.import`，重绘并重新导入 9 张专属怪图。
  - `scripts/core/GameCatalog.gd` 增加地图外观配置与合并查询。
  - `scripts/core/SimWorld.gd` 在刷怪时使用地图命名，更新专属登场阈值与权重，并为喷吐弹幕、跳蛙预警和爆炸脉冲接入地图配色。
  - `scripts/render/BattleStage3D.gd` 绑定新贴图，按实际像素高度和碰撞半径计算世界尺寸，挂载方向同步的共享几何与材质。
- **核心实现摘要**
  - 三张地图的五种基础职能怪分别使用 15 张独立贴图。重绘的 9 张专属怪延续各图材质与色调。24 张图均为单帧 26–34 像素、输出 3 倍的双帧图。
  - 常规波次在 3% 进度后以 38% 总权重抽取本图专属怪，两种各占 19%。现有怪物机制 ID、碰撞半径和生命值配置保持兼容。原有 63 行 RNG 调用逐行比对一致，渲染层不消费世界 RNG。
  - 盾牌、背囊、炮管和推进翼复用共享 Mesh。盾的世界朝向与移动向量同向，精英带双环和肩甲。足部按贴图透明边距落地，悬浮怪保留轻微浮空。
- **与原方案差异 / 补充说明**
  - 通用 `elite_bruiser` 沿用原精灵图，使用地图名称、主题底环与肩甲区分。三张专属守门精英图均已重绘。
  - 使用 18 个配件材质缓存覆盖三图。无头专项每图构建 230 只怪物，复制同类怪物后缓存大小不增长。两个窗口渲染器分别跑每图 24 只的场景以验证真实 GPU 绘制。
- **自测命令与输出摘要**
  - 贴图生成与 Godot 4.7.2 无头导入均退出 `0`。逐张验证 24 个 PNG、导入元数据及非空引擎导入缓存。五类基础怪的路径在三图互不相同。

    ```bash
    python3 /home/mec/文档/lol_game/tools/generate_placeholder_sprites.py
    export XDG_DATA_HOME="$(mktemp -d)"
    export XDG_CONFIG_HOME="$(mktemp -d)"
    /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game --import
    timeout 25s /home/mec/.local/bin/godot --headless --path /home/mec/文档/lol_game -- --profile smoketest --smoke-test
    ```

    ```text
    [SmokeTest v6] ALL SINGLEPLAYER & CO-OP SYSTEMS PASSED ZERO ERRORS!
    [TASK-006] 15 distinct biome atlases, colored VFX and 18 shared part materials PASSED
    ```

  - 标准冒烟、无头模型专项、OpenGL Compatibility 和 Vulkan Forward+ 专项全部退出 `0`，最终日志无 `ERROR:`、脚本或 Shader 编译错误、解析错误与断言失败。窗口模式有桌面装饰与帧调度协议警告。
  - 三图各通过破门后 180 帧双端锁步验证，玩家、怪物、RNG 和锚点快照一致。重跑 TASK-005 三图三档专项也通过。临时场景及脚本已从项目清理。
