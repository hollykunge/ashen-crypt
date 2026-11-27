# 女主（body_f_v2）

琥珀色长腿、踮脚的皮影底身，游戏里的女主角（`scripts/gear_styles.gd` 的 `who_for`）。衣服、护甲按槽叠在上面。
美术原稿在 `source/`：分片 PSD（`body_f_v2.psd`、`.ora`）、部件预览 `parts-preview.png`。`source/` 有 `.gdignore`，Godot 不扫描。

- **左右一律是角色本人的左右**：`upper_arm_right.png` 就是右上臂。人物侧身朝右，骨骼里**近侧 = 右**（画在身体前面，右手握刀拳），**远侧 = 左**（压暗）。
- 躯干连着内裤是一整块，胳膊、腿挂在躯干的两肩、两胯铆钉上（`far_shoulder` / `far_hip`）。
- 脚单独一件，挂在小腿下端；刀借刀客的（`parts.weapon.src`）。

## 装备

每件上衣、护腕、护腿、靴子记一个款式名（`item.style`，在炉坊里选），皮影按款式名换这一槽的部件图。
款式图放在 `gear/<槽>/<款式名>/`，文件名同 `parts/`；`gear/styles.json` 列出每个槽画了哪些款式。没画的部件用光身原图。
每个槽换哪些部件写在 `rig.json` 的 `slots`：

| 槽 | 部件 |
|---|---|
| armor 上衣 | 躯干、上臂、头（头饰跟着上衣换）、前后裙片、两节飘带 |
| gloves 护腕 | 前臂、手 |
| greaves 护腿 | 大腿、小腿 |
| boots 靴子 | 脚、靴筒 |

- 裙片、飘带、靴筒是 `equipment_only`：只在款式目录里有这张图时出现，光身不显示。
- 前裙片挂在胯前、跟着大腿抬；后裙片挂在后胯、垫在远侧腿后面（部件的 `z`）；飘带挂在近侧上臂，两节往下垂、慢半拍晃。
- 款式目录的 `outfit.json` 写画布四周多留的边 `margin`，单张图可以在 `files` 里另写（凤冠的羽毛伸出头很多）。

### 出一套新装备

1. 在 `prompts.json` 里照 `parts_fenghuo` 加一种，参考图换成新设计图，跑 `N=3 ../gen.sh body_f_v2 <种类>` 出 3 张拆件排布图（3 行 4 列，白底）。
   设计要点：后裙片到小腿、流苏和头饰垂饰短、抹胸和腰带盖住底身的浅色内衣、**不用白色**（切件时白色会被抠掉）。
2. 挑一张，照 `source/fenghuo_fit.json` 写每格放到哪个款式目录，跑 `python3 ../fit_gear.py body_f_v2 source/<图> source/<配置>.json`。
   它按格子切件、逐件对齐到光身部件，打印重合度，出一张 `.check.png` 对齐检查图。新件（裙片、飘带）的铆钉位置要在 `rig.json` 里写 `pivot`。
3. 把款式名加进 `gear/styles.json`，在 `demo.json` 里加一套看走、跑、劈砍。

看动作、调参数（在仓库根目录）：

```sh
godot --path mobile res://prototype/cutout/demo.tscn -- body_f_v2
godot --path mobile res://prototype/cutout/tuner.tscn -- body_f_v2
```
