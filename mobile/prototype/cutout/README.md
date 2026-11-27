# 月夜皮影角色

男主斗笠少年位于 `piying/`，女主位于 `body_f_v2/`（底身和装备的做法见 `body_f_v2/README.md`）。两套角色各自在 `parts/` 保存透明部件，`rig.json` 保存关节、层级和动作参数，原稿放在 `source/`。

从仓库根目录运行以下命令可查看动作或打开调参面板。将末尾的 `piying` 改为 `body_f_v2` 即可查看女主。

```sh
godot --path mobile res://prototype/cutout/demo.tscn -- piying
godot --path mobile res://prototype/cutout/tuner.tscn -- piying
```

战斗与行装通过 `scripts/puppet_hero.gd` 加载同一套骨骼。精怪和月夜布景的原稿分别保存在 `monsters/source/` 和 `stage/source/`。
