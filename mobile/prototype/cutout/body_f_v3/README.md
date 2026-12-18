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

## 装备（五只妖精）

做法跟 v2 一样（见 `body_f_v2/README.md`「出一套新装备」），设定图是 `docs/art/yaojing/roster-3.png`，每只裁一张 `source/<id>_ref.png`。
Windows（Git Bash）下 Python 要用 UTF-8 模式，否则读中文 json 报 gbk 错：

```sh
# 在 prototype/cutout 下
PYTHONUTF8=1 python make_template.py body_f_v3 body_f_v3/source/huohu_fit.json     # 排换装底图
bash gen.sh body_f_v3 dress_huohu                                                  # 出 3 张拆件图（prompts.json）
PYTHONUTF8=1 python fit_gear.py body_f_v3 source/dress_huohu-1.png body_f_v3/source/huohu_fit.json
godot --path mobile --script res://tests/_joint_shot.gd -- 火狐 out.png stand body_f_v3   # 在仓库根目录，放大拍一张
```

- **火狐**（`gear/*/火狐`）：狐狸头（自己的狐狸脸，红发马尾和狐耳）、低胸托胸抹胸和低腰带、上臂金臂环、前臂细毛边、贴着踮脚画的红靴（`clip`，外形跟光身脚一样）；短火焰裙是前裙片，**大尾巴借后裙片的位置**（挂后胯、垫在腿后）。
  头按脖子上的铆钉对齐（`rivet_at`），margin 200。
  教训：第一版让 AI 换了圆脸咧嘴、炸毛大头、平底短靴、厚毛抹胸，头大脚短像矮人，也不性感。**头的大小跟光身一样，头发收拢，鞋画在踮着的脚上，胸口别用厚毛盖住**。旧图在 `source/old/`。
  第三版又把光身原脸原样搬过来，用户说每只长相应该不一样，于是用 `face_huohu` 只改脸（参考图是已出好的拆件图，其余照抄），选了 `source/face_huohu-2.png`，对比图 `source/huohu-face.jpg`。
- **五只的脸各不相同**，但都要好看、成年、性感，头和光身一样大。在出拆件图的 prompt 里写明这张脸，别写「保留参考图的脸」：

  | 妖精 | 脸型 | 眼睛和妆 | 嘴和神情 |
  |---|---|---|---|
  | 青蛇 | 长窄瓜子脸 | 细长上挑的半睁眼、青绿竖瞳、鬓角青鳞妆 | 墨绿薄唇，不笑，冷眼俯视 |
  | 火狐 | 尖下巴、高颧骨 | 上挑杏眼睁开、琥珀橙瞳、红色飞挑眼线、额心红狐火纹 | 珊瑚红唇，一边嘴角勾起坏笑 |
  | 蜘蛛 | 成熟鹅蛋脸 | 厚重眼皮、紫黑眼影、泪痣、黑纱遮一只眼 | 深梅色唇，似笑非笑 |
  | 鲤鱼 | 圆润脸（成年，只是最显年轻） | 大圆眼、齐刘海、脸颊金鳞点 | 微张嘴，一脸认真 |
  | 花妖 | 心形脸 | 泪汪汪往上看、八字眉、花瓣泪痕 | 粉唇抿着，怯生生 |

- 换了 PNG 要先 `godot --headless --path mobile --import` 再拍，否则拍到的是旧图。预览 `source/huohu-preview.jpg`。
- 前裙片挂点 `at` 从 v2 搬来时在胯下，已上移到腰带（y 345）。
