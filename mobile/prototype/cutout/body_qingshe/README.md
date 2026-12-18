# 青蛇 · 碧绡（从分层 PSD 切的整套皮影）

原稿是 `source/蛇精-碧绡-换装分片.psd`（蜘蛛 · 夜络在 `../body_zhizhu/source/`，做法完全一样）。
PSD 分四组：身后部件（青绡 / 蛛足、长纱）、换装素体（胸贴和丁字裤的光身，按骨头分好层）、精修原画（露肤补丁和五官，隐藏着，没用）、戏服与饰件。
游戏里直接穿戏服，没有单独的光身；不拿兵器，出招是空手的。

## 重新切

```sh
# 在 mobile/prototype/cutout 下
PYTHONUTF8=1 python psd_to_rig.py body_qingshe        # 写 parts/、rig.json，出 source/split-check.png
godot --headless --path mobile --import                  # 仓库根目录，换了 PNG 先导入
godot --path mobile --script res://tests/_yaojing_shot.gd -- body_qingshe out.png stand,ready,walk,run,attack   # 几个动作隔几帧拍一排
godot --path mobile res://prototype/cutout/tuner.tscn -- body_qingshe                                         # 调参面板
YAOJING=青蛇精 godot --path mobile --script res://tests/_cutout_battle.gd -- 输出目录 4 25                   # 进游戏打一场截图
```

## 自己画锚点

双击 `../anchor_tool.bat`（或 `python anchor_tool.py`），浏览器开 http://localhost:8765。在原画上拖关节圆、裙子切线、飘带和蛛足的折线，
「保存并重切」约 10 秒，右边看弯折；「拍游戏动作」用游戏引擎拍站、备战、走、跑、出招。
底图是 PSD 的「换装素体」组（光身），量尺寸、下刀都以光身为准；同一刀口再切一套穿衣的。
`parts/`＋`rig.json` 是穿衣的（游戏用），`parts_nude/`＋`rig_nude.json` 是光身的（工具里看）。
画的圆写进 `split.json` 的 `anchors`，没画的关节仍由程序算；存之前的那一版在 `split.prev.json`。

怎么切都写在 `source/split.json`（坐标是 PSD 画布像素），`rig.json` 里调过的动作参数、缩放、tilt 重切时保留。

## 分片的规矩（为了动起来不难看）

- **一块皮子一根骨头，只在关节处切。** 关节点是原画里的铆钉（`joints`），每节转轴以上只留以铆钉为圆心的圆头，
  原画顶端带着的一块肩膀、胯会被裁掉，不然转正以后会从肩上、胯上翘出来。
- **胳膊、腿转正**：两颗关节钉竖成一条线；手、脚跟着前臂、小腿一起转，保持原画里的手势和踮脚。
  胸腔、骨盆、头一起转，脊柱竖直和胯线水平各让一半，原画的 S 形身段大体留着。
- **胸腔和骨盆分两节**（`chest` 挂在骨盆的 `waist` 上）：前倾大半给胸腔（`chest_share`），走路时胯和胸腔反着扭（`walk.waist`），
  腰上的接缝被腰封盖住。
- **前裙片拆三片**：`belt_line` 以上是腰封（叠在骨盆上，层级最高，底边羽化），以下按 `split_line` 分近侧、远侧两片，
  各跟自己那条大腿摆（`follow`），迈步时裙子分开，不被整片扯歪。蜘蛛正中的红坠子用 `keep_center` 留给腰封，不劈成两半。
- **袜子在脚踝线切开**：脚背那截归脚，抬脚时跟着脚走。
- **飘带、长纱、披帛是链**（`chains`）：沿一条折线切成几节，每节挂在上一节末端，相邻两节互相叠 12 像素、子节边缘羽化；
  每节用弹簧追「原画里垂的角度 + 风往后带 + 微微飘」，越往末梢越软，身子、胳膊一动就慢半拍甩起来。
- **蛛足**：根部原来被胳膊挡着，补的是乱色条。每条从真腿画到的地方（`end`）切掉往里的部分，最里面那一节在红宝石关节处
  转向躯干、拉长伸进躯干轮廓里 `inset` 像素，转轴就在那里，胳膊怎么动都看不到断口。八条各自错开相位慢慢摆，出招时一起往上张开。
- **原画缺的地方**：碧绡远侧大腿被近侧大腿挡住，只补了一条斜片，迈步会露出切口，所以用近侧大腿左右翻过来代替（`mirror_of`）。

## 还可以再做

- 耳坠、发饰的玉坠、腕饰的坠子单独做成小摆锤（现在跟着头、前臂一起动）。
- 五官层（精修原画组）拆出来做眨眼。
- 远侧大腿翻过来以后，外侧胯线在走路往前迈时有点鼓，介意的话可以手修 `parts/thigh_left.png`。
