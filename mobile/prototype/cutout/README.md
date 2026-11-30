# 月夜皮影角色

游戏里的角色只有五位传说女神（九天玄女、女娲、涂山女娇、何仙姑、嫦娥，名单在 `scripts/roster.gd`）和精怪。五位女神共用底身 `body_f_v3/`，主线游戏用的就是它；旧底身 `body_f_v2/` 还留着凤火、青蛇两套装备图，供小样和重画参考（做法见 `body_f_v2/README.md`）。每套底身在 `parts/` 保存透明部件，`rig.json` 保存关节、层级和动作参数，原稿放在 `source/`。女神们握的刀在 `weapons/dao.png`。

从仓库根目录运行以下命令可查看动作或打开调参面板。

```sh
godot --path mobile res://prototype/cutout/demo.tscn -- body_f_v3
godot --path mobile res://prototype/cutout/tuner.tscn -- body_f_v3
```

战斗与行装通过 `scripts/puppet_hero.gd` 加载同一套骨骼。精怪和月夜布景的原稿分别保存在 `monsters/source/` 和 `stage/source/`。
