# v-slice-codename-engine

CNE（Codename Engine）的能力，接到 V-Slice 架构上。

**宿主引擎：`FunkinCrew/Funkin`（官方源码）。资源：`FunkinCrew/funkin.assets`（官方 assets 子模块）。**
不使用 NovaFlare / nfe 的任何代码或资源。

---

## 一、思路

不做双引擎同进程，V-Slice 是唯一宿主，CNE 的东西以两种形态进来：

| CNE 侧的东西 | 在 V-Slice 里的形态 |
| --- | --- |
| 谱面 / 舞台 / 角色 XML | 转成 V-Slice 的 JSON 契约（chart 2.0.0 / stage 1.0.2 / character 1.0.2） |
| 事件、on-beat、note 回调 | 一个 `Module`：`source/funkin/cne/CneCompatModule.hx` |
| 舞台坐标偏差 | 编译期补丁 + 运行时按数据判定（见下） |

舞台坐标偏差规则（按你的要求实现）：

- XML 头写了 CNE（`<!DOCTYPE codename-engine-stage>`，或根节点 `engine="cne"` / `cne="true"`）→ `cne.positionBasis = "cne"`，坐标按 CNE 语义（精灵左上角 + `characterOrigin`）换算；
- 没写 → `positionBasis = "vslice"`，原值直接用。

判定发生在 `CneStageBinder.resolveCharacterPosition()`，由 `Stage.hx` 的坐标赋值处调用，所以同一份数据里两种舞台可以混着放。

## 二、补丁（`patches/`，全部对齐上游 `source/funkin/...`）

| 补丁 | 落点 | 作用 |
| --- | --- | --- |
| `0001-stage-cne-position.patch` | `play/stage/Stage.hx` | 角色坐标改走 `CneStageBinder` |
| `0002-register-cne-module.patch` | `modding/module/ModuleHandler.hx` | `loadModuleCache()` 里注册 `CneCompatModule` |
| `0003-data-cne-fields-stage.patch` | `data/stage/StageData.hx` | `StageData.cne` + `StageDataCharacter.cne` + `StageDataProp.cne` |
| `0004-data-cne-fields-character.patch` | `data/character/CharacterData.hx` | `CharacterData.cne` |

四个都能 `git apply --check` 通过。

## 三、数据与资源（`overlay/`）

由 `tools/export_upstream.py` 生成，布局按官方 assets 子模块的约定：

```
overlay/preload/data/songs/<id>/<id>-metadata.json   # 23 首，metadata 2.2.4，多难度合一
overlay/preload/data/songs/<id>/<id>-chart.json      # 每首一个文件，notes 按 easy/normal/hard 分键
overlay/preload/data/stages/<id>.json                # 9 个舞台
overlay/preload/data/characters/<id>.json            # 27 个角色
overlay/shared/images/stages/<id>/*                  # 舞台图集（含 XML 图集描述）
overlay/shared/images/characters/<id>/*              # 角色图集
overlay/songs/<id>/*.ogg                             # 伴奏 / 人声
```

转换来源是 CNE 侧真实数据：`charts=67 metadata=23 stages=9 characters=27`，契约校验通过。
官方 assets 里已有的图/音频会被同路径覆盖成 CNE 版本；CNE 独有的 id（如 `philly-nice`、`mall-evil`）作为新增条目存在。

## 四、构建

CI：`.github/workflows/build-windows.yml`（`workflow_dispatch` 或 push main 触发）

1. 克隆 `FunkinCrew/Funkin` → `C:\w\engine`（短路径，hxcpp 模板类名太长）
2. `git submodule update --init --depth 1 assets` 拉官方资源
3. `tools/apply_overlay.ps1 -Engine C:\w\engine`：打 4 个补丁 + 拷 CNE 层 + 铺 overlay
4. `haxelib git hmm https://github.com/FunkinCrew/hmm` + `hmm install`（37 个依赖）
5. `haxelib run lime build windows`
6. 打包 `export/release/windows/bin` → artifact `windowsBuild`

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

## 五、已知缺口

- `tutorial` 没有 `Voices.ogg`（CNE 侧本来就缺）。
- 19 个舞台图集 XML 缺失，对应道具会退化成静态帧。
- 我们的 metadata 原写 `2.2.8`，导出时统一改成上游当前的 `2.2.4`。
- CNE 的 `Alt Anim Note` 在 V-Slice 里没有等价物，单独落在 `<id>-cne-notetypes.json` 旁挂文件里。