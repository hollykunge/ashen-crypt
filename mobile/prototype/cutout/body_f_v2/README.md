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
- 前裙片挂在胯前、跟着大腿抬（`follow` 0.6：只跟一部分，长前片不会整块翻起来）；后裙片挂在后胯、垫在远侧腿后面（部件的 `z`）；飘带挂在近侧上臂，两节往下垂、慢半拍晃。
- 款式目录的 `outfit.json` 写画布四周多留的边 `margin`，单张图可以在 `files` 里另写（凤冠的羽毛伸出头很多）。

### 出一套新装备

衣服一律画在裸模自己的部件上，不另画肢体：外形、关节端头跟裸模一模一样；关节按人工标的点拼（见下）。

1. 照 `source/qingshe_fit.json` 写拆件配置：3 行 4 列，每格放到哪个款式目录。
   穿在身上的件（头、躯干、上臂、前臂、脚）写 `base`（裸模部件图）和 `like`（同一张），新件（裙片、飘带、靴筒）只占空格。
   跑 `python3 ../make_template.py body_f_v2 source/<配置>.json`，把裸模部件按同一个缩放排成底图（`template`）。
2. 在 `prompts.json` 里照 `dress_qingshe` 加一种：参考图一是底图，二是设计图；要求每件在原位原样画上衣服，空格里画新件。
   跑 `N=3 ../gen.sh body_f_v2 <种类>` 出 3 张。设计要点：后裙片到小腿、流苏和头饰垂饰短、抹胸和腰带盖住底身的浅色内衣、**不用白色**（切件时白色会被抠掉）。
3. 挑一张，跑 `python3 ../fit_gear.py body_f_v2 source/<图> source/<配置>.json`。
   base 件按底图的缩放还原、只找位置，`clip` 按裸模轮廓裁掉多出来的；新件写 `pivot`（顶端挂点），靴筒、脚踝环写 `rivet_at`（脚踝关节在靴筒图里的位置）。出一张 `.check.png` 对齐检查图。
4. 把款式名加进 `gear/styles.json`，在 `demo.json` 里加一套看走、跑、劈砍；放大核对用 `godot --path mobile --script res://tests/_joint_shot.gd -- <款式名> <输出.png>`。

**关节靠人工标点拼**：相连两节按各自画的铆钉中心对上。`python3 ../mark_joints.py body_f_v2 export` 每套出一个分层 PSD 到 `source/marks/`（光身、凤火、青蛇、红金高跟靴），每个部件一个图层，最上面一个空的 `MARK` 图层。
在 `MARK` 图层上，每颗关节铆钉正中点一个纯品红 #FF00FF 实心圆点（直径 4～12 像素，只标关节，装饰上的钉不标），存盘后跑 `python3 ../mark_joints.py body_f_v2 read`：
裸模的点写进 `rig.json`，装备的点写进各款式 `outfit.json` 的 `joints`，穿上时骨骼按这些点搭；出一张 `source/marks/检查.png` 核对。装备图重切后要重新导出、重新标。

看动作、调参数（在仓库根目录）：

```sh
godot --path mobile res://prototype/cutout/demo.tscn -- body_f_v2
godot --path mobile res://prototype/cutout/tuner.tscn -- body_f_v2
```
