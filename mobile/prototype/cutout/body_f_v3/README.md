# 女角色共用底身（body_f_v3，皮影美型）

所有女角色（凤火、青蛇、狐女、道姑、舞姬……）共用的光身：琥珀色透光皮子、关节小金钉、身材夸张，头上不戴首饰。
每个角色的脸、发型、头饰和衣服都按 v2 的装备做法画在这套部件上（头算在上衣槽里换），骨骼和动作参数是从 v2 搬过来的。

- 拆件图：`source/parts-<序号>.png`（`source/gen_parts.sh` 出图，参考 v2 的部件排布 `v2-parts-layout.png` 和选定画法 `beauty_ref.png`），用的是 `parts-2.png`。
- 切件和关节：在 `prototype/cutout` 下跑 `python3 body_f_v3/source/build_rig.py body_f_v3/source/parts-2.png`，
  按排布给 15 件命名、切到 `parts/`，在每件上找「暗圈包着亮心」的铆钉当关节，照 v2 的 `rig.json` 写本套的 `rig.json`（缩放按腿长换算，游戏里身高和 v2 一样）。
  `source/rig-check.png` 上红十字是找到的关节。找得不准的话照 v2 的办法人工标（`mark_joints.py`）。

## 自己调（调参面板）

```sh
prototype/cutout/tune.sh body_f_v3      # 在 mobile 目录下运行
```

左边实时看人动，右边拖滑块；滑块表在 `tuner.json`（头和身材、站姿、猫步三组），左上角下拉框切「站姿 / 猫步 / 劈砍 / 站直对比」，
拖哪组的滑块预览就自动切到那个动作。满意了点「保存」写回 `rig.json`（第一次保存前备份成 `rig.json.bak`），「撤销改动」回到上次保存的样子。
站姿是 `ready`（`ready_calm` 打开：不颠、慢呼吸、重心轻轻挪），对打里没出招时就摆这个；猫步是 `walk`，`sway` 是每步扭胯的幅度。

```sh
godot --path mobile res://prototype/cutout/demo.tscn -- body_f_v3                      # 看走、跑、劈砍
godot --path mobile res://prototype/yizhe/duel.tscn -- hero=body_f_v3                  # 换这套底身打一场（还没画装备，显示光身）
```
