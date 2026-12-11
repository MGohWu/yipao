# 交接说明（HANDOFF）

> 最后更新：2026-12-11 19:29／代码 **3.67**（竖屏车模再放大一档）。**已出 `iphoneos27.2` 包**（run `48772428272`）。给「换一台电脑继续」或「隔几天回来」的自己看。
> 代码、文档、产物全在 GitHub，**不依赖任何一台本地机器**；本地只有对话记录。
>
> **2026-12-11 本机复核：** 3.51–3.63 那一串都是在云电脑上做的。这次回到本机，按 3.63 的源码重校了一遍正文——
> 充电线 `ChargingCable` 在 3.56 就整段删了、控制条参数在 3.57/3.63 换过一轮，旧描述都已标注「历史」，别再照着做。

## 一、现在到哪了

| 项 | 值 |
| --- | --- |
| 应用名 | Leap跑（`CFBundleDisplayName`，App 与小组件同名） |
| 当前版本 | `MARKETING_VERSION = 3.67`（见 `ios/project.yml`） |
| 最新产物 | **3.67**：`DTSDKName = iphoneos27.2`、`DTXcode 2720`（run `48772428272`），3,290,449 字节，未签名 |
| 仓库 | https://github.com/MGohWu/yipao （public，GPL-3.0，三端源码） |
| Bundle ID | `app.silver9175.tomato8924` / `.widget` / `.tests` |
| App Group | `group.ab6938971b3fa793.1`（**运行时解析**，见第五节第 1 条） |
| 部署目标 | iOS 18.2；Xcode 26 / 27 都能编 |

包是**未签名**的，用 Sideloadly / AltStore / ESign 自己签。装机后第一次打开要信任证书：
设置 → 通用 → VPN与设备管理。

## 二、换电脑：从零到出包

### 1. 拿代码

```bash
git clone https://github.com/MGohWu/yipao.git
cd yipao
```

**已经 clone 过的老副本先同步。** 一直在云电脑上跑时，本机很容易落后十几个版本
（2026-12-11 实测：本机停在 3.50，远端已经 3.63）。动手前先看 `git log -1`，
`git pull` 被网络拦住就用：

```bash
python3 tools/sync_pull.py            # 只报告哪些文件不一样
python3 tools/sync_pull.py --write    # 落盘，行尾按 .gitattributes 判定
```

### 2. 想在本机开 Xcode 才需要（可选）

```bash
cd ios
brew install xcodegen
xcodegen generate          # 生成 LeapControl.xcodeproj，它不入库
open LeapControl.xcodeproj
```

第三方依赖只有 `ios/Vendor/GmSSL/GmSSL.xcframework`，已随仓库提供。签名见 `ios/SIGNING.md`。

### 3. 出包（**本机不需要装 Xcode**）

编译和单测都跑在 GitHub Actions 的 macOS 机器上。最省事的是仓库自带脚本：

```bash
export GH_TOKEN=<你的 PAT，classic，勾 repo + workflow>
python3 tools/build.py            # 默认 macos-26-intel
python3 tools/build.py xcode-27   # 要 iOS 27 SDK / Duo 侧边控件形态时
bash tools/build.sh ...           # 同一个东西的薄壳，嫌 python3 长就用它
```

脚本 dispatch → 轮询 → 下载 artifact → 就地解出 `.ipa`。

### 4. 手机也能出包

1. 打开 `https://github.com/MGohWu/yipao/actions`
2. 左边 **Build unsigned IPA** → 右边 **Run workflow** → `main` → 绿色按钮
3. 等 5～15 分钟（排队时更久）
4. 这次 run 页面最下面 **Artifacts** → 下载 `Paopao-iOS-unsigned`
5. 解压得到 `跑跑-iOS-unsigned.ipa`（文件名写死在构建脚本里，与显示名无关）

跑单测同理：**Unit tests** → Run workflow，`only` 留空跑全量。
`CarSnapshotScriptTests` 偶发挂（要 WKWebView 的 WebGL），重跑即过。

**出包不需要电脑，改代码需要。** 手机能做的上限就是触发构建、下载、签名、安装。
改代码需要一个能跑 WorkBuddy 的桌面环境（Windows / macOS 都行，不必是 Mac）；
这个对话不会自动搬过去——**上下文就在这份 HANDOFF 里**，新会话读完接着干。

## 三、两档 runner，选之前先想清楚

| runner_label | 镜像 | Xcode / SDK | 适合 |
| --- | --- | --- | --- |
| `macos-26-intel` | Intel | Xcode 26 | **默认**。池子空、出包快 |
| `xcode-27` | arm64 | Xcode 27.2 / iOS 27.2 SDK | 需要 iOS 27 独有控件形态（如 Duo 侧边控件）时用；**容量极低**：2026-12-09 实测连投约 30 个才命中 1 个，其余都在 15 分钟排队超时 `cancelled`。对策是解除 concurrency 后**一次并行投 5 个**，命中率约 ×5 |

判断「这次 run 是不是我这次提交」**必须看 `head_sha`**：dispatch 之后 workflows 列表
可能还在显示上一次 run，只看时间会认错包。

## 四、仓库地图

```
ios/                     iOS 应用（SwiftUI + XcodeGen）
  project.yml            版本号、Bundle ID、entitlements 都在这
  LeapControl/
    App/                 VehicleStore（登录/接口/轮询）、BLEVehicleController、
                         TripRecorder、ChargeRecorder、AlertCenter、BackgroundKeeper
    Core/                LeapClient（四查询接口）、LeapModels、TripLog / ChargeLog
                         及 Cloud* 云端合并、RecordingPolicy、VehicleAlerts
    Features/            HomeView（首页英雄图）、QuickControlBar、ChargingCard、
                         ChargeView、RecordsKit、TripHistoryView、ServicesView…
    Shared/              VehicleSnapshot（App Group 落盘）、ControlIntents
                         （小组件直控）、CoordinateTransform、VehicleWidgetViews
  LeapWidget/            ActivityKit 小组件 + Control Widget
  scripts/build-ipa.sh   CI 里真正干活的打包脚本
android/                 安卓端（Kotlin，独立 Gradle 工程）
harmonyos/               鸿蒙端（ArkTS）
carprobe/                车况探针小工程
docs/UI-PROPOSAL.md      UI 改版提案
tools/                   构建 / 推送辅助脚本（见下）
.github/workflows/       build-ipa.yml、tests.yml、build-car-apk.yml
```

### 代码地图（按文件）

| 文件 | 管什么 |
| --- | --- |
| `DesignSystem/LeapStyle.swift` | 全部视觉令牌：配色、圆角、`LeapBackground`（MeshGradient 极光）、`GlassCard` |
| `DesignSystem/LeapGlass.swift` | iOS 26 液态玻璃 / 18~25 毛玻璃降级 |
| `Features/HomeView.swift` | 首页：车图展台（`VehicleHero.stage`）、里程/温度卡、状态条、充电枪 overlay |
| `Features/QuickControlBar.swift` | 首页控制条：扁平图标 + 名称、绿底高亮、长按拖拽排序 |
| `Features/ChargingCard.swift` | 首页充电卡：充电中 / 完成态（完成态给「解锁充电枪」，cmdid 192） |
| `Features/VehicleLocationView.swift` | 位置页：全屏地图 + 上下渐隐 + 底部浮卡 |
| `Features/ServicesView.swift` | 服务页：本周概览 + 三个入口 |
| `Features/RecordsKit.swift` | 记录页公共件：分段控件、汇总 hero、标签、同步状态行 |
| `Features/TripHistoryView.swift` | 行程记录（云端 + 本机 + 补记合并） |
| `Features/ChargeHistoryView.swift` | 充电记录（同上） |
| `Core/CloudTripLog.swift` | 云端逐趟记录解析与合并（`CloudTripMerge`） |
| `Core/CloudChargeLog.swift` | 云端充电记录解析与合并（`CloudChargeMerge`） |
| `Core/TripLog.swift` | 本机切段状态机（`TripTracker`）：60 秒 + 熄火 + 插枪 |
| `Core/ChargeLog.swift` | 本机充电切段（`ChargeTracker`） |
| `Core/LeapClient.swift` | 全部云端接口，含签名、旧的 drivingrecord、云端历史（多形态探测） |
| `Shared/VehicleSnapshot.swift` | 快照落盘 + **App Group 运行时解析** |
| `Shared/ControlIntents.swift` | 小组件/控制中心直控，`canDispatchDirectly` 判定 |

### tools/ 里的两个脚本

- `build.sh`：一键 dispatch + 等 + 下载 IPA。
- `sync_pull.py`：反向的兜底——把本地工作区对齐到远端（默认只报告，`--write` 才落盘）。
- `api_push.py`：**git push 通道不通时的兜底**。用 Git Data API 把本地文件写成远端
  main 上的一个 commit，不碰历史。受限网络里 `github.com:443` 的 git 通道会被拦，
  只有 `api.github.com` 通——本项目的改动长期靠它推上去。

  ```bash
  GH_TOKEN=... python tools/api_push.py "提交说明" ios/LeapControl/Features/HomeView.swift
  ```

  路径相对仓库根目录，可一次给多个。它读的是本地 git 对象（已按 `.gitattributes`
  归一化行尾），**不要绕过它直接上传原始字节**，否则远端会混进 CRLF 版本。

## 五、几个必须知道的实现细节

### 1. App Group 断链（3.36，别再踩）

换手机、换证书重签之后，重签工具会给 entitlement 的 app-groups 换组名，但 `Info.plist`
里还烙着旧名。结果是小组件侧 `UserDefaults(suiteName:)` 和 `containerURL` 全 nil，
组件永远显示旧数据。

现在 `Shared/VehicleSnapshot.swift` 的 `SnapshotStore.appGroup` 是**运行时**按候选解析：
`Info.plist` 的 `YPAppGroup` → `embedded.mobileprovision` 的 `Entitlements.app-groups`
（appex 沿 `bundleURL` 上两级找主 App 的描述文件）→ 默认 `group.ab6938971b3fa793.1`，
逐个用 `containerURL` 实测，第一个能用的才算数。

兜底：`ControlIntents.canDispatchDirectly` 除了看 App Group 里的开关，还
`|| OperationPasswordStore().hasPassword`（钥匙串），组名再变直控也不会集体失灵。

### 2. 首页车图几何（3.45–3.47，3.50 / 3.56 修订过）

**先记住视角**：`realcar.png` 里车头朝屏幕左，所以看到的是**车身左侧**（右侧朝里）。
`R = F × U`，`F=(-1,0,0)` 时 `R=(0,0,-1)`。之前注释里写成「右后 45°」，害得锚点、
枪线绕向连着返工两轮——**是左后**。

两张图两套姿态（3.47 起）：

| 状态 | 资源 | 缩放 | 用途 |
| --- | --- | --- | --- |
| 平时 | `RealCarC10PurpleFront`（左前 3/4） | `idleCarScale 0.76` | 车头朝观众，左侧身朝外 |
| 插枪 | `RealCarC10Purple`（左后 3/4） | `chargeCarScale 0.76` | 把充电口那面转正（**3.56 起不再画线**） |

两个系数现在**都是 0.76**：两张原图车身高度都是 436px，之前 idle 的 0.845 让平时态比插枪态高 11.2%，切换姿态会「胀」一圈。宽度差（idle 722 vs charge 828）是左前 3/4 的横向投影本来就短，不跟着配——按车高配平才对。

- `realcar.png`：1100×445，紫色 C10，左后 3/4；
- `realcar-front.png`：同画布 1100×445，车身缩到 950px 宽、底边 y≈431，
  两轮下方各压一小片接地阴影（**别在整条车底铺一条**，前唇那会糊出黑斑）。
- 抠图用 rembg/u2net（GrabCut 在这一张上两次失败，湿地面反光那张会更惨）。模型在
  `~/.rembg/models/u2net/u2net.onnx`，国内从
  `hf-mirror.com/tomjackson2023/rembg/resolve/main/u2net.onnx` 下。
- 调色：gamma 0.68（只提暗部）、饱和 0.74、R×0.93、B×1.10。
- **充电线 `ChargingCable` 已在 3.56 整段删除，别再照旧参数去画。** 它按「铺满画布 × 0.76」
  算落点，展开态缩下去以后整条飘到车身中段，真机上是一道括号形淡灰线；插枪现在改由
  「左后 45° 车图 + 充电卡」表达。
- 下面这组实测值留着当历史（哪天真要重做能省一遍标定）：充电口盖板中心
  **(0.684, 0.393)**（像素 752,175；四边 x 730–775 / y 155–195，**不是腰线起点 0.408**）、
  后轮心 (707, 350) 半径 92.4、落地线 y≈414。

改这类贴合几何的图形，**先出像素级验证图再改代码**——肉眼看模拟器判断不了几像素的差。

### 3. 首页驶入动画（3.39）

`heroArrived` 驱动，`spring(response: 0.65, dampingFraction: 0.72)`。触发点两个：
`onAppear` 和 `onChange(hSizeClass)` 的 compact→regular。跨帧要 `Task.sleep(60ms)`，
否则同一帧内状态被合并，动画不播。

### 4. 快捷控制条（3.43 → 3.57 → 3.63，**参数被改过两轮**）

现在的形态：展开态是**真圆钮**（`circleChrome`，52pt 直径，车下只摆一排四颗）；
竖屏 3.63 起**两排常显**（`alwaysExpanded: true` + `maxRows: 2`，第 9 项起才进
「更多控制」弹层），不再需要点「更多」才能看到第二排。

| 参数 | 作用 |
| --- | --- |
| `columns` | 一行几个（竖屏 4，展开态车下 4） |
| `iconOnly` | 只画图标不写名称（展开态车下那排） |
| `chrome` / `foreground` | 有没有底板 / 前景色（弹层里传 `.white`） |
| `alwaysCollapsed` / `alwaysExpanded` | 强制收起 / 强制展开，**两个同时传以常显为准** |
| `limitRows`（HomeView 里叫 `maxRows`） | 最多渲染几排，多出来的进弹层 |
| `circleChrome` | 圆钮形态，52pt |

**历史（3.43/3.44 的扁平格子，只在回退时用）**：24pt 单色图标 + 11pt 名称、间距 7、
行高 62、按下 0.96 + `spring(0.34, 0.82)`。**尺寸别再照设计稿的 100px 写**——那是 1280px
画布上的，换算成点是 24–25pt，按 100pt 写会大得离谱。

### 5. Duo 上「没适配」其实是三件事叠在一起（3.49）

症状：横屏时 App 只画在窗口中间一条竖屏信箱里、两边全黑；竖屏时底部 Tab Bar 被窗口下沿切掉。

三条根因，少修一条都不好：

1. **`project.yml` 锁了竖屏**（`INFOPLIST_KEY_UISupportedInterfaceOrientations: UIInterfaceOrientationPortrait`）。
   窗口一横过来，系统只能按竖屏比例把 App 信箱化。
2. **高度基准取的是整块屏幕**。`HomeView` 原来读 `scene.screen.bounds`（540×760），
   而不是窗口（300×522），算出来的车图把首屏顶出可视区，Tab Bar 就落到窗口外面。
   现在读 `scene.coordinateSpace.bounds`——窗口自身，且同样不受 Tab Bar 动画影响。
3. **构建用的 SDK**。iOS 26 SDK 编出来的包在 Duo 上拿不到可缩放窗口（和 iPad 上
   老 App 落进 Slide Over 就信箱化同一个机制）。**必须用 `xcode-27` 池**（Xcode 27.2 /
   iOS 27.2 SDK）。3.46~3.48 全是 Intel 池出的，所以「最近的版本都没适配」不是代码没写，
   是构建环境给不了。核验方式：解包看 `DTSDKName` 是不是 `iphoneos27.2`。

**后续（3.50 起已经做了，这里别再看旧结论）**：展开态早就不是「单列硬顶」了——
3.50 拆成左车右控两栏，3.54–3.57 又照小米汽车 Duo 版整块重排（左栏读数卡 + 功能条 +
入口清单、右栏车居中可转、右缘让位给系统竖导轨），3.63 把同一套 UI 也搬回了竖屏。
细节看第六节的 3.50–3.63。

### 8. 冷启动的车图交接（3.65）

**症状**：每次打开 App 都先闪一下，然后才是 3D 模型。

**三层原因，缺一条都会闪**：

1. **占位一直是 2D**。`staticVehicle` 无论 3D 能不能用都先亮着，3D 首帧到了才交叉淡入——
   实车照片和 WebGL 渲染完全是两种画风，对换那一下就是「闪」。
2. **3D 来得太晚**。`loadCarModel()` 排在 `validateSession` → `refresh` 之后，还要请求
   `carpicture/3d/key`；WebView 往往在开屏一两秒后才挂上。
   → `Core/CarModelCache.swift` 按 VIN 存一份解析好的描述，`startLoggedInSession` 里
   **同步**恢复（只在资源包已在盘上时），WebView 第一帧就开始加载。
3. **就绪报早了**。`CarModel3DView` 原来「把 blendIntoBackground 排上 JS」就算首帧，
   而那次 `PMREMGenerator.fromScene` 烘环境贴图要一两百毫秒，这期间画布还带着
   渲染器自带的底色，图层一亮就是白闪。→ 改成等 `evaluateJavaScript` 的完成回调。

**现在的行为**（`VehicleHero`）：

- `expects3D`：`prefers3D` 且 `carModel.has3DPackages`（缓存同步就有）。2D 车型不受影响。
- 3D 车开幕时 `showsPlaceholder == false`——舞台先空着，光池与落影还在（`heroGlow` 是
  `.background`，不跟着 offset 走）。模型到了直接驶入（入场动画也等 `entranceReady`）。
- 兜底两档：2.5s 还没拿到资源目录 → 照片上台；目录有了却一直不出首帧 → 再等 3.5s 强上。
  **照片一旦上台就 `placeholderLatched` 锁住**，中途确认是 3D 车也不抽走（否则变成
  「照片一亮一灭」）。
- 就绪交接 0.3s（原来是 `withAnimation(.easeOut(0.35))` 写在 3D 视图的 onReady 里）。

**3.65 第一次修没修干净，原因值得记住**：`session` 是 `VehicleStore.init` 里**同步**从钥匙串
读出来的（为了让首页第一帧就知道登没登录），所以 RootView 的第一帧就是首页，而
`bootstrap()` / `startLoggedInSession()` 全排在那一帧**之后**。缓存恢复放在后者里，
首帧时 `carModel` 仍是 nil，判断不出是不是 3D 车，只能先亮照片——于是照样闪。

3.66 的两处补救：

- `restoreCachedCarModel` 挪到 `VehicleStore.init` 末尾（只读一个 JSON；叠图那步
  `composeLayers: false` 留给后台）。2D 车型的描述也恢复——首页为一个布尔值
  不该再等一次网络。
- `expects3D: Bool` 换成 `modelKind`（`.none / .unknown / .threeD`）。
  **「还不知道」不能当「不是」**：缓存为空时先按住照片，等接口回来再分。
  看点仍是 `store.carModelRoot` 在不在，避免「一亮一灭」。

**验收**：冷启动应该看到——空舞台（有光池）→ 车驶入。装新包后**第一次**可能还是会
先出照片（Caches 里还没有描述，`.unknown` 走 2.5 秒兜底）；第二次起就该干净了。
如果第二次仍闪，看 `CarModelCache.load` 有没有命中（缓存文件在
`Caches/CarModel/model-<VIN>.json`）。

### 7. 记录的电量口径（3.64，照 jiulipu 搬过来的）

**行程**：耗电 = 标准续航（CLTC/WLTC 3257/3260）差 × 系数。
系数 = 剩余能量 ÷ 同刻续航（有 `dumpEnergy` 最准）→ 容量×SOC÷续航 → 官方百公里电耗 → 0.17，
夹在 0.05~0.50。**动态表显续航不许进账**——它会随驾驶习惯重估，差值里混着伪耗电。
护栏：续航没降（在充电）、掉幅 > 里程×3+5km（信号跳变）、续航 <20km → 一律 nil，
界面上显示「—」而不是编一个数。补记的行程也走同一套（用断档两端的快照）。

**充电**：主口径 = V×I **梯形积分** + 空窗补估；SOC 差只作兜底与交叉验证。
- 梯形：末段恒压阶段功率往下掉，矩形（左端点）会系统性高估。
- 空窗：两帧间隔 >10 分钟就不桥接（桥接等于凭空造电），改用两端 SOC 差 × `kwhPerPercent`，
  补出来的度数单列成 `gapEnergyKwh`，界面写「补估 X kWh」。
- 覆盖率 <60% 或两条口径偏差 >10% → 标「估算」，不拿去对账。
- 采样 60 秒节流存一份（慢充 8 小时约 480 点），封口时统一结算。

**还没搬的**：费用那一层（电价表/分时摊派/实付更正/成本预测）——那是另一块，涉及设置页
和台账存储，等这一层在真机上验过再说。

### 6. 通知提醒（2.10 起）

三个提醒：**未锁车超时**（默认 10 分钟，设置里可改 5/10/20/30）、**开始充电**、
**充电完成**。判定在 `Core/VehicleAlerts.swift`（纯逻辑，11 条单测），投递在
`App/AlertCenter.swift`。

- 未锁车：车没在开 + 锁状态**明确**未锁，持续到时限才提醒一次；锁上即复位。
  读不到锁状态（`nil`）不提醒——那可能只是信号没上报。
- 开始充电：连续两帧确认，挡掉功率抖动；**冷启动时已经在充不提醒**，否则每次开 App 都弹假提醒。
- 充电完成：从在充变不在充，且车说 `1149 == 2` 或枪还插着；拔枪走人不提醒。
- **为什么不是远程推送**：原厂用 APNs + 厂商服务端，注册 token 的接口没有公开资料，
  证书在厂商手里。第三方要真推送得自建服务器存车主密码轮询，代价大于收益，所以做成本地通知。
  代价是 App 得还活着：**打开「后台记录」**（低精度定位保活，60 秒一帧）才能在锁屏后收到；
  把 App 从后台划掉就一条都不会来。
- 权限在第一次打开开关时才请求，不在启动时弹。开关状态存 App Group，按类别各一个键。

## 六、版本脉络（3.30 以后）

| 版本 | 改了什么 |
| --- | --- |
| 3.30–3.33 | 充电/行程录制本地化、云端合并、记录页 |
| 3.34 | 确认构建在云端：`xcode-27` 镜像自带 Xcode 27.2 / iOS 27.2 SDK，本机无需装 |
| 3.35 | 首次保存操作密码后主动 `reloadVehicleSurfaces()`；中/大卡直控未开启时状态行提示 |
| 3.36 | **修复 App Group 断链**（第五节第 1 条） |
| 3.37 | 用 `xcode-27` 重出 3.36，零代码改动（验证 Xcode 27 兼容） |
| 3.38 | 对标 GitHub 同类项目（leapauto / ha-leapmotor-cn / leapmotor-mate）后补「充电完成态解锁充电枪」 |
| 3.39 | 首页英雄图驶入动画（速度线、落影 0.15→1） |
| 3.40 | 充电枪线 overlay 第一版（5.5pt 柔光 + 流动虚线，方案后被否） |
| 3.41–3.43 | 快捷控制条三轮重做：方形卡 → 长条玻璃卡 → 扁平 25pt 图标 + 11pt 文字在下 |
| 3.44 | 快捷控制柔化：24pt monochrome、7pt 间距、行高 62、按压 0.96 |
| 3.45 | 车图换官方 45° 图（pcauto g4），rembg 抠图 + 调色。当时写成「右后」，实际是**左后**（车头朝左） |
| 3.46 | 充电口锚点修正到盖板中心 `(0.684, 0.393)`，绕行路径改「向下 → 沿轮拱左前缘 → 贴地左拖」 |
| 3.47 | 车图拆两套姿态：平时左前 3/4，插枪才切到左后 3/4 并画线，0.45s 交叉淡入 |
| 3.48 | 宽屏构图改按实测宽度（≥560pt）判断，不再信 `horizontalSizeClass`——Duo 分屏/侧栏会骗人 |
| 3.49 | **Duo 窗口适配**：放开横屏 + 高度基准改读窗口 + 用 iOS 27 SDK 构建，见第五节第 5 条 |
| 3.50 | 展开态改两栏：左车右控（控制条 3 列），状态卡整行铺开；宽屏判据补「宽>高×1.12」；车图平时态 0.845→0.76，与插枪态严格对齐车高。**已出 `iphoneos27.2` 包**（2026-12-09，`xcode-27` 池，约 30 投 1 中） |
| 3.51 | 展开态构图收紧：右栏 42%→34%（下限 250→210），车模可视宽度 +22~30%；车图画布高度 1.8→1.05 倍，去掉车上下各约 87pt 的空白；右栏面板在车高内垂直居中，状态卡用 Spacer 贴底；控制条不满一行改居中。**已出 27.2 包**（run `48204519629`，5 分钟命中） |
| 3.52 | **特斯拉式竖屏**：车图左右各出血 12pt + 放大 1.10（占屏 49%→约 70%），画布高度按图宽反推（`phoneCanvasRatio`）；电量/续航从左上角搬到车下方横排；**实车图自带的轮下两块阴影已清掉**，`heroGlow` 两层椭圆改成一条极淡横向光带，羽化起点 0.80→0.92。**已出 27.2 包**（run `48209080049`，3 分钟命中） |
| 3.53 | 读数下移**只保留在展开态**：新增 `compactHeader`（只有车名+车况）给展开态用，`dashboardHeader` 恢复 3.51 的竖排读数给竖屏用；竖屏不再出现车下那条 `rangeReadout`。车图近满宽、去阴影、横向光带保持不变。**已出 27.2 包**（run `48216672000`，3 分钟命中） |
| 3.54 | **展开态整屏重做（照小米汽车 Duo 版那套）**：背景换 `WideStageBackground` 黄昏天光；左侧一列浮层（电量/续航两块读数卡、充电/空调两枚胶囊、位置/行程/里程/胎压/设置一列入口）；右侧车居中、车下改 4 枚纯图标 + 更多控制；最右竖导轨接管一级导航。竖屏完全不动。`QuickControlBar` 新增 `iconOnly` / `chrome` / `foreground` 三个参数（走 Environment 下发） |
| 3.55 | **左栏照视频重排**：两块**正方形**读数卡（大数字+单位、右上圆形图标、底部信息带「续航 313 km」「设定 22°C」，替掉原来的比例条）；充电/空调胶囊图标套圆底；清单行高按窗口高度自适应（`wideMenuRowHeight`，44~58），图标改描边圆环，行 46→44~58。竖屏不动。**已出 27.2 包**（run `48427201599`，第 5 批命中） |
| 3.56 | **实机问题修复**（用户给了 Duo 展开 + 竖屏实拍）：① 车图画布 `canvasRatio` 1.05→**1.22**，`heroFeather` 不再啃轮胎下沿（实机轮子像被切一半）；② **删掉 `ChargingCable` 整段**——它按「铺满画布×0.76」算落点，展开态缩放下整条飘到车身中段，实机是一道括号形淡灰线，插枪态改由「后 45° 车图 + 充电卡」表达；③ 删掉自定义 `wideRail`——iOS 18 `TabView` 在 regular 尺寸类下本就有竖导航，实机是两条叠在一起；改为 `wideTrailingGutter = 72` 纯让位；④ `QuickControlBar` 新增 `alwaysCollapsed`，展开态只留一排四个、无「更多控制」、不写竖屏记忆值；⑤ 插枪时整行读数卡换成同高**深色紧凑充电卡**（`wideChargingCard`，充电中/完成 + 百分比 + 目标 + 进度条），替掉 200pt 高的白卡 `ChargingCard`；⑥ 左栏套 `ScrollView`（`basedOnSize`）兜底，矮窗口不再把「里程统计」从中间切断。竖屏不动。**已出 27.2 包**（run `48441344289`，第 1 批命中） |
| 3.57 | **展开态照小米汽车 2.11 的 Duo 版整块重排**（用户给了小红书图集，要求「一模一样的布局和 UI」）：左栏 30%→**41%**；读数卡改 **1.51:1**（参考图 213×141），底部信息带从内嵌胶囊改成**横贯整卡的分隔线**；充电/空调合成**一张卡 + 中缝**；清单行首改**圆角方框描边**、行高上限 62；顶栏改成「车名 + 车况小图标 | 续航大数字 + 电量细条 + 电池图形」；车下四颗**真圆钮**（`QuickControlBar.circleChrome`），下面一颗「更多控制」胶囊 → 弹层；**恢复右侧浮动导轨**（3.56 误删）；背景加重（深夜蓝→紫→暖橙地平线 + 27 颗星）；`VehicleHero.draggable` 车模可拖（**3.58 推翻**：要旋转不是平移）。坑：`socFraction` 与竖屏同名，改名 `wideSocFraction` |
| 3.58 | **车模改成「转」+ 右缘去重**（用户实拍：右缘两条导轨并排、车只能平移不能转）：① 删 `draggable` / `heroDrag` / `dragOffset`；② `VehicleHero.prefers3D`——展开态默认 3D，手指拖由渲染器 OrbitControls 转，能看车头/车侧/车尾；③ **实测这台 C10 有 3D 包**（录屏里车能 360° 转），`spinnable` 只是 3D 起不来时的兜底：2D 图绕竖直轴 `rotation3DEffect` ±26° + 水平位移 + 极轻明暗，`spinEnabled` 按「有没有 3D 资源」判，有真 3D 不接；④ 删自绘 `wideRail`——iOS 26 的 `TabView` 在 regular 宽度下自己浮一条玻璃胶囊，3.57 又画一条才成双，`wideTrailingGutter = 72` 只让位、HStack 用 `Color.clear` 占住；⑤ 舞台 `canvasRatio` 1.18→**1.42**、3D 画布 `size*1.95` 放大 `1.34`、2D `carBoost` 1.10 |
| 3.59 | **照实机录屏修 3D 车**（用户给了 9.5s 手指转车的录屏）：① 车头转到侧后被**一道竖直切线硬切**——`radius: 11` 是竖屏那档，展开态画布只有 250pt 宽，车转 90° 时车身长度投影超出画布被 WebView 裁掉；`CarModelParam.serverJSON` 加 `radius` 参数、`CarModel3DView.cameraRadius` 透传，展开态用 **13**，`scaleEffect` 1.34→**1.22**；② 3D 车**没有接地影**、像飘在地平线上：`heroGlow` 加 `prefers3D` 分支（0.78 宽 / 4.5% 高 / 34% 黑 / y=0.90）；③ 背光面黑成一团：3D 层 `.brightness(0.035)`（加性，透明区不受影响）；④ 画布 `canvasRatio` 1.42→1.36 |
| 3.60 | **主屏与展开态统一成一套 UI**（用户：「那把主屏的 UI 和风格也改成展开后那种显示方式吧」「主屏和展开后的风格 UI 都要一致」）：竖屏不再另起一套，改成同一套组件的单列堆叠——表头（车名 + 车况图标 + 续航大数字 / 电量细条 / 电池）、两张 1.51:1 读数卡（插枪换充电卡）、充电\|空调功能条、3D 车 + 4 颗圆钮 + 「更多控制」、六行入口清单；背景两形态共用 `StageBackground`（原 `WideStageBackground` 改名，竖屏也从白底改黄昏）；`stageTopBar` / `rangeBlock` / `assistCard` / `menuCard` / `menuRow` 全部参数化（`compact`），删掉 `dashboardHeader` / `statusGrid` / `statusCard` / `meterRow` / `rangeReadout` / `chargeCardBlock` / `compactHeader` 等 **581 行**旧竖屏代码；清单补「车门车窗」（展开态原先根本点不到），5 行→6 行、行高按六等分；「更多控制」弹层提到两形态共用；竖屏也默认 3D 可转（`threeDRadius: 11`）。**已出 27.2 包**（run `48469348732`，第 1 批 4 分钟命中） |
| 3.61 | **照 3.60 竖屏实拍修遮挡**：① Duo 内屏竖拿（约 375×500pt）宽度仍算 regular，iOS 26 的 `TabView` 把 tab bar 换成**右缘玻璃胶囊**，车右侧和最右那颗空调圆钮被压在底下——新增 `phoneSidebarGutter`（regular 时 72），竖屏内容整体让位；② 系统状态栏也在右上角，「390 km」跟 12:12 / 环形电量叠在一起——表头 `trailing` 让 78，续航条 76→70、藏掉电池图形；③ 车头被画布左缘切（画布硬放大 1.22 + `threeDRadius: 11` 太近）：改 12，`phoneHeroSize` / `phoneMetricCardHeight` 改按「扣掉侧栏让位」的可用宽算；④ 底部留 8pt 缝，别让「更多控制」压在悬浮 tab bar 下。**已出 27.2 包**（run `48470486335`，第 1 批 4 分钟命中） |
| 3.62 | **车头被切 + 触觉反馈**：① 3.61 的车头切不是模型出界，是 `.scaleEffect(1.22)` 放大后超出画布，被 `heroFeather` 的 mask 按 bounds 裁掉——竖屏画布只有 271pt（让掉 72 给侧栏），1.22 两侧各溢 30，而 mask 只认视图 bounds。新增 `VehicleHero.threeDScale`（展开态 1.22 保留，竖屏传 1.0），`threeDRadius` 12→13，2D 兜底 `carBoost` 1.10→1；② 触觉反馈铺开：清单六行 / 充电｜空调功能条 / 充电卡 / 「更多控制」/ 弹层关闭都加 `ControlHaptic.light()`；3D 车拖动加一个只观察不消费的 `UIPanGestureRecognizer`（`cancelsTouchesInView = false` + 允许同时识别），每滑 46pt 震一下；2D 转台每 7° 震一下。**已出 27.2 包**（run `48472324388`，第 1 批 3 分钟命中） |
| 3.67 | **竖屏 3D 车模放大一档**：`threeDRadius` 竖屏 12.5 → 11.5（≈+8.7%），展开态保持 12.5。竖屏画布只有 271pt 宽（让掉侧栏 72），同半径下比展开态小一圈，所以两形态不再同档 |
| 3.66 | **3.65 不够的那一半**：`session` 是 `VehicleStore.init` 里同步读出来的，首页第一帧就在，而缓存恢复原来放在 `startLoggedInSession`（首帧之后）→ 首帧仍分不出是不是 3D 车，照片照样先亮。恢复挪进 `init`（`composeLayers: false`）；2D 车型的描述也恢复；`expects3D` 改三态（none / unknown / threeD），缓存为空时按「还不知道」先不亮照片。另：`threeDRadius` 13→12.5，车模放大约 4% |
| 3.65 | **冷启动不再「先闪一张 2D 照片再出来 3D」**：`Core/CarModelCache` 把车模型描述按 VIN 缓存，启动第一帧就能挂 WebView（不用等三次网络往返）；3D 就绪改成等抠背景脚本真正跑完再报；`VehicleHero` 在 3D 车型开幕时不摆照片，舞台先空着、模型到了直接驶入，照片只在 2.5s / 6s 两档兜底时上台。详见第五节第 8 条 |
| 3.64 | **行程/充电电量改用 jiulipu 口径**：新增 `Core/RecordEnergyPolicy.swift`——行程耗电 = 标准续航差 × 系数（禁用动态续航，护栏：续航没降/掉幅>里程×3+5km/续航<20km 一律不出数），充电电量 = 梯形积分 + 空窗补估（>10min 不桥接）+ SOC 口径复算，>10% 偏差与<60% 覆盖率在界面标「估算/口径差」。详见第五节第 7 条 |
| 3.63 | **主屏两排控制常显**（用户：「解锁上锁那两排想显示完全，直接不用拖动，往上调整位置」）：`QuickControlBar` 新增 `alwaysExpanded`（常显、不给收起入口）和 `limitRows`（竖屏只渲染两排，第 9 项起进「更多控制」弹层）；竖屏改 `alwaysExpanded: true` + `maxRows: 2`，`phoneHeroSize` 改成**按高度驱动**——先扣掉表头 52 / 读数卡 / 功能条 / 两排圆钮（52×2+8）/ 更多控制，剩下的才给车（画布 `size × 1.95`），车高随窗口自适应；控制区 `padding.top` 2→0、更多控制 10→8 整体上提；8 项以内不再显示「更多控制」胶囊。**已出 27.2 包**（run `48473881567`） |
## 七、已知问题（重要，别重复踩）

### 1. 国区拿不到官方逐趟行程 / 充电明细

`POST {appCenter}/carownerservice/mileage/daily/detail/page` 对国区账号返回
`{code:-1, data:null, message:"发生错误"}`；`charge/daily/detail/page` 通但恒 0 条。
而两个接口的可用性探测 `…/vail/startTime/query` 都回 `code=0`——说明命名空间存在、
签名鉴权全对，是服务端不给数据。

证据链：8 种入参形态（秒/毫秒/日期 × 数字/字符串分页 × pageSize 20/50 × 带不带 timeZone）
全 -1；3 条路径（含 `v3/api/drivingrecord/…`）、3 种车身号字段（`vin`/`carvin`/`carVin`）
都试过；国区第三方项目 `leapmotor-mate-cn` 的 `docs/CHINA-MARKET.md` 明写
「官方逐筆行程／充電歷史匯入｜尚未支援；不能用每日能耗假造逐筆行程」。

已做的处理（`Core/LeapClient.swift`、`App/TripRecorder.swift`）：探测收敛到 3 条路径 ×
3 种形态，成功就记住、连败 3 次后改为一天试一次；界面不再挂服务端原话，改成一句
「官方明细暂不可用，下面的记录都来自本机」。

**以后要再试**：唯一有依据的办法是抓官方 App 的包（Stream / Charles + 证书），
看它到底打哪个 host、path、body。没有抓包就不要继续猜参数。

### 2. 3D 车模不能用 `.realistic` 地图样式 / 高程

首页车模是 WebView 渲的，地图（位置页）必须用平面 `.standard`：国内高程数据覆盖不全，
用 3D 样式的地方会整屏空瓦片。

### 3. 构建脚本必须 LF 行尾

脚本改 `.yml` / `.sh` 时写成 CRLF，runner 会报 `env: bash\r: No such file or directory`
（exit 127）。本地是 Windows 检出时全是 CRLF，仓库 `.gitattributes` 已强制
`*.swift / *.sh / *.py / *.yml` 用 LF。

### 4. Swift 侧的小坑

- `Int` 不能直接传给 `CGFloat` 参数，写 `CGFloat(46 - row * 13)`。
- 泛型结构体（`VehicleHero`）里不能有存储型 `static`，用计算属性。
- 改完 Swift 先跑花括号配平脚本（剥注释和字符串后 depth 应为 0）再推，省一次 CI。

## 八、凭据

- GitHub PAT 不入库。自己建一个（classic，勾 `repo` + `workflow`），只放本机
  `GH_TOKEN` 环境变量里。
- 车控账号密码、操作密码都在设备钥匙串 / App 内，不在代码里。

## 九、下一步待办

1. **竖屏（Duo 内屏竖拿 ≈375×500pt）**：3.61 让开了右缘 72pt 侧栏和右上状态栏（「390 km」曾和
   12:12 / 环形电量叠在一起），实拍还没确认是否全部躲开——再截一张竖屏首页对一遍。
2. **展开态 3D 车旋转**：3.59 把 `threeDRadius` 放到 13 解决「车头被竖切线硬切」，
   3.62 又给竖屏单独降到 1.0 倍缩放。极限角度（转到接近 90°）是否还有裁切没有实测。
3. **3.63 的车高是「扣掉表头 52 / 读数卡 / 功能条 / 两排圆钮 / 更多控制之后剩下的高度」**，
   更矮的窗口（浮窗 300×520 这种）会不会把车压到看不清，需要试。
4. 充电记录接云端统计接口（`charge/statistic/days` 是通的，能对账）。
5. 桌面小组件跟着新配色重画一版。
6. 设置页还留着旧的圆角/间距，没跟 2.7 的设计令牌对齐。
7. 云端明细见第七节第 1 条——抓包前别再试参数。
