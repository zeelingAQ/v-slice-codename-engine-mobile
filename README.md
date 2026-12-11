# v-slice-codename-engine

CNE（Codename Engine）的能力，接到 V-Slice 架构上。

**宿主引擎：`FunkinCrew/Funkin`（官方源码，0.8.7）。资源：`FunkinCrew/funkin.assets`（官方 assets 子模块）。**
不使用 NovaFlare / nfe 的任何代码或资源。

---

## 一、思路

不做双引擎同进程。**V-Slice 是唯一宿主，CNE 是副系统，只当数据源和事件源**：

| CNE 侧的东西 | 在 V-Slice 里的形态 |
| --- | --- |
| 谱面 / 舞台 / 角色 XML | 运行时直读（`data/cne/`），或离线转成 V-Slice JSON 契约 |
| 舞台脚本 `.hx` | `CneScriptHost`，hscript 解释执行，按需启用 |
| `[StateRedirects]` | `CneStateRedirect`，包装 `FlxG.switchState` 的工厂闭包 |
| 事件、on-beat、note 回调 | `Module`：`source/funkin/cne/CneCompatModule.hx` |

三条硬边界，CNE 层一律不越界：**不建 State、不接管相机、不反向调用引擎**。状态机、相机、渲染永远归 V-Slice。

舞台坐标偏差规则：

- XML 头写了 CNE（`<!DOCTYPE codename-engine-stage>`，或根节点 `engine="cne"` / `cne="true"`）→ `cne.positionBasis = "cne"`，坐标按 CNE 语义（精灵左上角 + `characterOrigin`）换算；
- 没写 → `positionBasis = "vslice"`，原值直接用。

判定在 `CneStageBinder.resolveCharacterPosition()`，由 `Stage.hx` 的坐标赋值处调用，同一份数据里两种舞台可以混着放。

## 二、目录约定

V-Slice 生效数据在 `data/`，CNE 原始格式在 `data/cne/`，两套不混：

```
assets/data/                      # V-Slice 契约（json）
├── songs/<id>/<id>-metadata.json
├── stages/<id>.json
├── characters/<id>.json
└── cne/                          # CNE 原始格式，引擎直接读
    ├── stages/<id>.xml            # 舞台 XML
    ├── stages/<id>.hx             # 舞台脚本（与 XML 同名同目录）
    ├── characters/<id>.xml        # 角色 XML
    └── states/<name>.hx | .hxc     # 被 [StateRedirects] 点名时优先跑这个
```

**旧位置 `data/stages/*.xml`、`data/characters/*.xml` 不保留，不做兼容查表。** 找不到 `data/cne/` 下的文件就当没有 CNE 数据，走纯 V-Slice 路径。

## 三、补丁（`patches/`，全部对齐上游 `source/funkin/...`，按文件名顺序 `git apply`）

| 补丁 | 落点 | 作用 |
| --- | --- | --- |
| `0001-stage-cne-position.patch` | `play/stage/Stage.hx` | 角色坐标改走 `CneStageBinder` |
| `0002-register-cne-module.patch` | `modding/module/ModuleHandler.hx` | 注册 `CneCompatModule` |
| `0003-data-cne-fields-stage.patch` | `data/stage/StageData.hx` | `StageData.cne` + `StageDataCharacter.cne` + `StageDataProp.cne` |
| `0004-data-cne-fields-character.patch` | `data/character/CharacterData.hx` | `CharacterData.cne` |
| `0005-camera-cne-mode.patch` | `play/PlayState.hx`、`play/stage/Stage.hx` | 相机偏移按 `positionBasis` 分流，CNE 舞台不吃 V-Slice 的脚底基准 |
| `0006-stage-cne-xml.patch` | `play/stage/Stage.hx` | 加载时先试 `CneStageXml`，命中就用 XML 覆盖缩放 / 角色位 / props |
| `0007-character-cne-xml.patch` | `data/character/CharacterData.hx` | `parseCharacterData()` 支持 XML 角色，只含 XML 的角色也进注册表 |
| `0008-stage-cne-script.patch` | `play/stage/Stage.hx` | 挂 `_cneScript`，转发 create / step / beat / update / kill |
| `0009-hscript-dep.patch` | `hmm.json`、`project.hxp` | 引入 `hscript 2.5.0` |
| `0010-state-redirect.patch` | 21 个文件 / 39 处 | `FlxG.switchState(() -> new X())` 改成 `CneStateRedirect.wrap('X', ...)` |
| `0011-cne-master-switch.patch` | `Preferences.hx`、`save/Save.hx`、`ui/options/PreferencesMenu.hx` | 设置里加 `CNE Compat` 总开关 |
| `0012-stage-registry-cne.patch` | `data/BaseRegistry.hx`、`play/stage/StageRegistry.hx`、`play/stage/Stage.hx` | 只有 XML 的舞台也进注册表；`Stage` 构造缺 JSON 时兜底到 `CneStageXml` |
| `0013-cne-song.patch` | `data/song/SongRegistry.hx`、`data/story/level/LevelRegistry.hx`、`data/story/level/Level.hx` | 直接读 CNE 歌曲目录，Freeplay 自动兜出单曲关卡 |

`0010` 的 39 处都是**单行无参**的 `FlxG.switchState`，带参数的构造（如 `ResultState({...})`）和 `openSubState(...)` 没有包装，保持原样。

## 四、CNE 层（`source/funkin/cne/`，随 `apply_overlay.ps1` 拷进引擎）

| 文件 | 职责 |
| --- | --- |
| `CneCompatModule` | Polymod Module，早先的事件派发壳；`context` 无注入点，实际空转 |
| `CneEventContext` / `CneLegacyEvents` | 老式「事件解释器」路线，现由 `CneEvents` 的转换路线取代 |
| `CneSong` | 把 `data/cne/songs/<id>/`（meta + charts + events）翻译成 V-Slice 的 metadata / chart 文本 |
| `CneEvents` | 把 CNE `events.json` 翻译成 V-Slice 事件（相机 / 抖动 / 滚速 / 动画），BPM Change 折进 `timeChanges` |
| `CneStageBinder` | `positionBasis` 判定 + 角色坐标换算 |
| `CneStageXml` | 读 `data/cne/stages/<id>.xml`，覆盖 `cameraZoom`、角色 x/y 与 `camx/camy`，按 `<sprite>` 顺序重建 props |
| `CneCharXml` | 读 `data/cne/characters/<id>.xml` 构造 `CharacterData` |
| `CneScriptHost` | 舞台 `.hx` 的 hscript 宿主 |
| `CneStateRedirect` | `[StateRedirects]` 的拦截与互斥判定 |
| `CneScriptedState` | 承载 `data/states/<name>.hx` 的状态壳 |

**角色 XML 属性映射**

| CNE 属性 | 映射到 V-Slice |
| --- | --- |
| `sprite` | `assetPath`（默认拼成 `characters/<sprite>`） |
| `asset` | 扩展属性，直接指定贴图路径，优先于 `sprite` |
| `icon` | `healthIcon.id` |
| `scale` / `flipX` | `scale` / `flipX` |
| `x` / `y` | `offsets` |
| `camx` / `camy` | `cameraOffsets` |
| `holdTime`（步） | `singTime`（默认 4） |
| `interval`（步） | `danceEvery`（默认 4 → 1.0 拍） |
| `antialiasing="false"` | `isPixel = true` |
| `<anim name anim x y loop fps flipX flipY>` | `animations[]`，`anim` 即 `prefix` |

`idle` 和 `dance` 无条件按循环处理，因为 CNE 在播放时才指定 loop，XML 里通常不写。

**舞台脚本宿主**注入 `Std / Math / StringTools / Reflect / Json / Type / Date`、`FlxG / FlxSprite / FlxTween / FlxEase / FlxColor / FlxPoint / FlxTimer`、`Conductor / PlayState`、`stage`、`dad / boyfriend / girlfriend`（`CneCharProxy`：`playAnim / dance / x / y / alpha / angle / visible / flipX`），回调 `onCreate / onUpdate / onStepHit / onBeatHit / onDestroy`。

性能上按需启用：加载时记录脚本里实际出现了哪些回调，没有的就直接返回；空脚本不挂宿主；抛异常即置 `failed` 单向停用，不会每帧刷错。

## 五、状态重定向与互斥规则

读 `modpack.ini` 的 `[StateRedirects]` / `[StateRedirects.force]`。命中时按以下顺序判定：

1. 保护名单 `ResultState` / `OptionsState` / `SaveOptionsState` / `OptionsSubState` —— **永远走 V-Slice**，CNE 不得覆盖；
2. V-Slice 侧 `Type.resolveClass(name)` 存在 → 屏蔽 CNE，走原生；
3. 否则看 `data/states/<name>.hx`（或 `.hxc`）是否存在 → 存在就由 `CneScriptedState` 接管，V-Slice 对应界面不介入；
4. 两侧都没有 → 原样 `new`。

`.hxc` 是 Polymod 的类语法，hscript 解释器解析不了，会判失败并交还原状态；要用 `.hxc` 得另做加载路径。

## 六、设置里的总开关

`Preferences → CNE Compat`（默认开）控制四项：舞台 XML、角色 XML、舞台脚本、状态重定向。

判定在每次调用时现查 `Preferences.cneCompat`，不是启动时缓存，所以关掉后下一首歌 / 下一次切状态立刻生效。当场已在跑的那个舞台脚本要等这首歌结束才散。

## 七、数据与资源（`overlay/`）

由 `tools/export_upstream.py` 生成，布局按官方 assets 子模块的约定：

```
overlay/preload/data/songs/<id>/<id>-metadata.json   # 23 首，metadata 2.2.4，多难度合一
overlay/preload/data/songs/<id>/<id>-chart.json      # 每首一个文件，notes 按 easy/normal/hard 分键
overlay/preload/data/stages/<id>.json                # 9 个舞台
overlay/preload/data/characters/<id>.json            # 27 个角色
overlay/shared/images/stages/<id>/*                  # 舞台图集
overlay/shared/images/characters/<id>/*              # 角色图集
overlay/songs/<id>/*.ogg                             # 伴奏 / 人声
```

转换来源是 CNE 侧真实数据：`charts=67 metadata=23 stages=9 characters=27`，契约校验通过。官方 assets 已有的图/音频会被同路径覆盖成 CNE 版本；CNE 独有的 id（如 `philly-nice`、`mall-evil`）作为新增条目存在。

内置内容里已移除 Dr Mario 相关（2 歌 / 2 舞台 / 3 角色）。

## 八、构建

CI：`.github/workflows/build-windows.yml` / `build-android.yml`（`workflow_dispatch` 或 push main 触发）

1. 克隆 `FunkinCrew/Funkin` → `C:\w\engine`（短路径，hxcpp 模板类名太长）
2. `git submodule update --init --depth 1 assets` 拉官方资源
3. `tools/apply_overlay.ps1 -Engine C:\w\engine`：按文件名顺序打全部补丁 + 拷 CNE 层 + 铺 overlay
4. `haxelib git hmm https://github.com/FunkinCrew/hmm` + `hmm install`
5. `haxelib run lime build windows|android`
6. 打包产物 → artifact `windowsBuild` / `androidBuild`

本地复现（Windows）：

```powershell
git clone --depth 1 https://github.com/FunkinCrew/Funkin.git C:\w\engine
cd C:\w\engine
git submodule update --init --depth 1 assets
cd <本仓库>
./tools/apply_overlay.ps1 -Engine C:\w\engine
cd C:\w\engine
haxelib run hmm install
haxelib run lime build windows
```

## 九、已知缺口

- `tutorial` 没有 `Voices.ogg`（CNE 侧本来就缺）。
- 19 个舞台图集 XML 缺失，对应道具退化成静态帧。
- metadata 原写 `2.2.8`，导出时统一改成上游当前的 `2.2.4`。
- CNE 的 `Alt Anim Note` 在 V-Slice 里没有等价物，落在 `<id>-cne-notetypes.json` 旁挂文件。
- 带参数构造的 `switchState` 与 `openSubState` 未纳入重定向包装。
- 曲目多格式扫描（CNE `meta.json` + `charts/*.json` 直接被 `SongRegistry` 读）未实现。