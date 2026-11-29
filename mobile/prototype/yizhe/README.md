# 皮影戏班巡演小样

验证"踩锣鼓点 + 影子离灯变大"的一折对打，加上外面一层巡演路线和碎片收集。不接正式游戏的存档和界面。

## 巡演路线（入口）

```sh
godot --path mobile res://prototype/yizhe/tour.tscn                  # 开窗口玩
godot --path mobile res://prototype/yizhe/tour.tscn -- fresh         # 清掉存档从头走
godot --path mobile --fixed-fps 30 res://prototype/yizhe/tour.tscn -- fresh auto cap=<目录> every=30
                                                                     # 机器人走完一趟并录帧
godot --path mobile res://prototype/yizhe/tour.tscn -- skip=3        # 把钟往后拨 3 小时，看挂机攒的供品（地图上按 T 也拨一小时）
godot --path mobile res://prototype/yizhe/tour.tscn -- fresh auto idle=2
                                                                     # 机器人每演完一村就当作离开了 2 小时
```

戏班从最下面出发，一站挑一个相连的村子往上走，第三站是岳王庙的大戏。每个村子闹的妖不同（山魈、缠藤精、火狐、岳卫），
谢戏给的碎片也不同：每只妖掉自己的碎片，村子再给一种特产（青鳞片或金莲瓣），演得越好给得越多。
碎片攒够了自动收进「图谱」：妖的头茬（再遇这种妖伤害 +50%）、青蛇戏服（换装、多一盏灯）、金莲灯台（叫好攒得快）。
走到头可以再走一趟，妖更凶，碎片和图谱都留着。存档在 `user://tour.json`，地图上按 Delete 清档。

**挂机上供**：演赢过的村子留一个徒弟驻场唱戏，乡亲按时往供桌上摆碎片（一半是村里特产，一半是那村的妖碎片）。
上回演得越好供得越快（满堂彩 20 分钟一片、叫好连连 30 分钟、台下稀落 45 分钟），每村供桌最多摆 8 片，摆满了就停，得回来收。
走开十分钟以上再回地图，会先告诉你离开了多久、攒了多少。点村子收那一村，点左上角供盘全收，碎片飞进图谱。
驻场跨巡演保留：上一趟演过的村子，这一趟走别的路也照样上供。

村子、妖、碎片、图谱、上供速度都在 `tour_state.gd` 的几张表里，加村子只要往 `VILLAGES` 里加一行。

## 读招对打（新战斗，先做了山魈）

一村一个妖王，进村打一炷香（两分钟）。不考手速，考看招：妖头顶亮一个字说它在干什么，你从四个动作里挑对的。

| 它在干什么 | 该按 | 按对了 |
| --- | --- | --- |
| 「扑」：往后一仰，两下板鼓「大」 | 挡（扑下来那一下） | 它被震开，露出破绽 |
| 「危」：离灯变大变糊、泛红，堂鼓越打越紧 | 闪（挡不住） | 它扑空，露出大破绽 |
| 「蓄」：蹲下发抖，金圈往里收 | 刺（打断） | 它一个趔趄，露出破绽 |
| 「隙」：破绽，往后仰着晃 | 砍 | 伤害最高，同一个破绽里一刀比一刀轻 |

它好好架着的时候砍会被弹开；刺随时能蹭一点。半血以后它急了：拍子变快，多了假扑（小锣「台」一挑没扑下来）和连扑。
挨一下灭一盏灯，灯全灭演砸；叫好攒满是满堂彩（添灯、伤害翻倍八秒）。香烧完它还没倒，它就跑了：评价降一档、不掉它的碎片。

```sh
godot --path mobile res://prototype/yizhe/duel.tscn                  # 单独打山魈（A 挡  S 闪  J 砍  K 刺，或 1–4）
godot --path mobile res://prototype/yizhe/duel.tscn -- auto debug    # 机器人打一遍，终端里打出每招和结算
godot --path mobile res://prototype/yizhe/duel.tscn -- hp=999        # 打不死，看香尽收场
```

**藤祟（古渡口）**：渡口的老艄公，答应等最后一个人上船才解缆，手里一直攥着那根缆绳。比山魈快半拍，四个按钮在它身上各换个用法：

| 它在干什么 | 该按 | 按对了 |
| --- | --- | --- |
| 「抽」：藤条扬起，一拍半就落 | 挡 | 震开，露破绽 |
| 「缠」：藤蔓贴地爬过来（蓝字），铙钹沙沙响 | 爬到脚下那一下砍（闪也躲得开，但不露破绽；挡会被缠住） | 斩断，露破绽 |
| 「结」：身前结一面藤盾（金字） | 刺，扎两下 | 盾破，露破绽；砍会弹开 |
| 「卷」：满台的藤卷过来，离灯变大泛红 | 闪 | 扑空 |
| 「等」：转身望着河，缆绳绷紧，锣鼓停了 | 什么都别按 | 它松一松缆绳，执念掉一截，露大破绽；这时动手它回身就是一鞭 |

半血后多了连抽和假抽。打赢了它松手解缆，缆绳落在地上。

```sh
godot --path mobile res://prototype/yizhe/duel.tscn -- foe=vine     # 单独打藤祟
```

路线图上柳溪村（山魈）和古渡口（藤祟）已经换成读招对打（`VILLAGES` 里写了 `duel: true` 的村子走 `duel.tscn`，打哪只看那村 `foes` 的第一只），
其余村子暂时还是锣鼓点一折。妖王的招表在 `duel.gd` 的 `MOVES` 和 `BOSSES` 里。

**画面（墨夜冷灯）**：对打不再画戏台和观众，整屏一张月夜背景图，地面对齐脚下；女主身后一团暖光，是画面里最亮的；
妖用 `shadow.gdshader` 的 `ghost` 压暗、镂空处透绿、外沿一圈紫光；按钮是暗漆描金。背景按妖分：`art/piying/night/bg_<妖 id>.png`
（没有就只铺黑底），图里的地面要在 68% 高度（`MOON_FLOOR`）。这套画风是从 `docs/art/style-explore/` 的十一版效果图里挑的 B。

## 单独一折

```sh
godot --path mobile res://prototype/yizhe/yizhe.tscn                 # 开窗口玩「石桥驱妖」
godot --path mobile res://prototype/yizhe/yizhe.tscn -- auto         # 机器人自己打一遍
godot --path mobile --fixed-fps 30 res://prototype/yizhe/yizhe.tscn -- auto cap=<目录> every=1
                                                                     # 每帧存图，结束时把锣鼓混成 <目录>/audio.wav
```

## 操作

| 手机 | 键盘 | 作用 |
| --- | --- | --- |
| 点屏幕 | 空格 / J | 金点「打」到线上时点：出招（点准了才有那声「仓」）；红点「挡」到线上时点：格挡 |
| 上划 | W / ↑ | 离灯：影子变大变糊，伤害 ×3，但挡不住 |
| 下划 | S / ↓ | 贴幕：影子缩回来，又能挡 |
| | R | 重来 |

点准了台下叫好，叫好攒满是「满堂彩」：添一盏灯，两小节伤害翻倍。挨打灭灯，五盏全灭就演砸了。连击每 12 下锣鼓加快一档。

## 一折的结构

开场锣鼓 → 四击头亮相 → 山魈（慢长锤，教出招和格挡）→ 火狐（快长锤，教离灯）→ 岳卫（急急风，半血离灯发狂，挡不住灭两盏灯）→ 收锣结算。

## 文件

- `luogu.gd`：锣鼓合成（仓才七台大冬）和按样本精确排拍的音序器，画面时钟跟着声音走
- `duel.gd`：读招对打：妖的招式表、四个动作、看招判定、一炷香、提示和结算
- `yizhe.gd`：（旧战斗）戏台、对打套路、判定、提示和结算；从路线图进来时按村子配置开演，演完掉碎片
- `tour_state.gd`：村子、妖、碎片、图谱的数据表、挂机上供和存档
- `tour.gd`：巡演路线图、村子详情、供盘和收供、图谱
- `shadow.gdshader`：影人离灯时的放大模糊；`ghost` 把妖染成夜色画风

## 装到 iPhone 试玩

导出配置「iOS 皮影试玩」（`export_presets.cfg`，不进仓库）带自定义特性 `yizhe`，`project.godot` 里 `run/main_scene.yizhe` 让它一打开就是巡演路线图。
包名 `com.dedu.ashencrypt.yizhe`，桌面上叫「皮影试玩」，和正式游戏是两个 App，存档互不影响。

```sh
cd mobile && godot --headless --path . --export-release "iOS 皮影试玩" ../out/ios-yizhe/piying.xcodeproj
cd ../out/ios-yizhe && xcodebuild -project piying.xcodeproj -scheme piying -configuration Release \
  -destination 'id=<手机 UDID>' -derivedDataPath build -allowProvisioningUpdates \
  DEVELOPMENT_TEAM=9PZ954XKBG CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" \
  PROVISIONING_PROFILE_SPECIFIER="" INFOPLIST_KEY_CFBundleDisplayName="皮影试玩" build
xcrun devicectl device install app --device <手机 UDID> build/Build/Products/Release-iphoneos/piying.app
```

手机 UDID 用 `xcrun devicectl list devices` 查。手机上没有清档键，要从头玩就删掉 App 重装。

## 装到安卓手机试玩

导出配置「Android 皮影试玩」（同样不进仓库），包名、桌面名和 iPhone 版一样，用 Godot 自带的调试签名。
需要 Godot 4.7.2 的安卓导出模板（`android_debug.apk` 等放在 `~/Library/Application Support/Godot/export_templates/4.7.2.stable/`）。
手机打开开发者选项里的 USB 调试或无线调试，`adb devices` 能看到就行。

```sh
cd mobile && godot --headless --path . --export-debug "Android 皮影试玩" ../out/android-yizhe/piying.apk
adb install -r ../out/android-yizhe/piying.apk
```

用无线调试时，导出会把 adb 重启一下，手机要过几秒才重新连上；`adb install` 报 no devices 的话先 `adb wait-for-device` 再装。
