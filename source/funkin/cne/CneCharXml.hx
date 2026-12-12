package funkin.cne;

import funkin.Paths;
import funkin.data.animation.AnimationData;
import funkin.data.character.CharacterData;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.data.character.CharacterData.CharacterRenderType;
import openfl.utils.AssetType;
import openfl.utils.Assets;

/**
 * 让引擎直接读 CNE 的角色 XML（`<!DOCTYPE codename-engine-character>`）。
 *
 * 入口条件：`assets/data/cne/characters/<角色id>.xml` 存在（角色 id 就是歌曲 metadata
 * 里 `playData.characters` 用的那个 id）。有 XML 时优先按 XML 构造角色数据，
 * 没有 XML 的角色完全走原来的 JSON 路径，不受影响。
 *
 * 字段对应关系（CNE → V-Slice）：
 *   sprite            → assetPath（默认 `characters/<sprite>`；可用 `asset` 属性覆盖，
 *                       例：asset="cne/characters/cne-qt/QT"）
 *   icon              → healthIcon.id
 *   scale             → scale
 *   flipX             → flipX
 *   x / y             → offsets（全局位移）
 *   camx / camy       → cameraOffsets
 *   holdTime（步）     → singTime（步，默认 4）
 *   interval（步）     → danceEvery（拍，= interval / 4）
 *   antialiasing=false → isPixel = true
 *   <anim name anim x y loop fps flipX flipY> → animations[]（anim = prefix）
 *   dance 原样保留：CNE 的 Character.dance() 也只在有 danceLeft+danceRight 时交替，
 *   否则只重播 idle，所以单条 dance 在两边都是死数据，不能自己造 danceLeft
 */
// 一张 Sparrow 图集的帧名单 + 每帧「图片矩形签名」，用于识别重复填充帧
// Haxe 的 typedef 只能放 module 级，类体内不合法。
typedef SparrowFrames =
{
  var names:Array<String>;
  var sigs:Array<String>;
}

class CneCharXml
{
  static inline var DEFAULT_HOLD_TIME:Float = 4;
  static inline var DEFAULT_INTERVAL:Float = 4;
  static inline var STEPS_PER_BEAT:Float = 4;

  // 除了 V-Slice 侧的 data/cne/characters，也直接吃 CNE 原生模组的 data/characters，
  // 移植时不用再把 XML 复制、改名、加包装属性。
  static function findXml(id:String):Null<String>
  {
    if (id == null || id.length == 0) return null;
    for (dir in ['cne/characters', 'characters'])
    {
      var p:String = Paths.xml('$dir/$id');
      if (Assets.exists(p, AssetType.TEXT)) return p;
    }
    return null;
  }

  public static function existsFor(id:String):Bool
  {
    return findXml(id) != null;
  }

  public static function buildFor(id:String):Null<CharacterData>
  {
    if (!funkin.Preferences.cneCompat) return null;
    if (!existsFor(id)) return null;

    var text:String = Assets.getText(findXml(id));
    if (text == null) return null;

    var root:Xml = null;
    try
    {
      root = Xml.parse(text).firstElement();
    }
    catch (e:Dynamic)
    {
      trace('WARN: CNE 角色 XML 解析失败: $id -> $e');
      return null;
    }
    if (root == null) return null;
    if (root.nodeName != 'character' && root.nodeName != 'char') return null;

    var sprite:Null<String> = attr(root, 'sprite');
    var asset:Null<String> = attr(root, 'asset');
    var assetPath:Null<String> = (asset != null && asset.length > 0) ? asset : (sprite != null ? 'characters/' + sprite : null);
    if (assetPath == null)
    {
      trace('WARN: CNE 角色 XML 缺少 sprite/asset 属性: $id');
      return null;
    }

    // V-Slice 里角色分两类：sparrow（按帧名前缀取帧）与 animateatlas（flxanimate 图集）。
    // CNE 的 XML 没有这个概念，用 type="animateatlas" 显式声明；不写默认 sparrow。
    var charType:Null<String> = attr(root, 'type');

    // 没写 type 时按资源形态自动判定：目录里有 flxanimate 的 Animation.json 就当 atlas，
    // 否则按 Sparrow（png+xml）。移植 CNE 模组时不需要手写 type="animateatlas"。
    var isAtlas:Bool = (charType == 'animateatlas');
    if (charType == null && assetPath.indexOf(':') < 0)
    {
      if (atlasExists(assetPath)) isAtlas = true;
    }
    var dataRenderType:CharacterRenderType = isAtlas ? CharacterRenderType.AnimateAtlas : CharacterRenderType.Sparrow;
    var dataAnimType:String = isAtlas ? 'symbol' : 'framelabel';

    // flxanimate 走 Paths.getLibrary()：assetPath 不带 "库:路径" 时按 preload 解析。
    // 所以先看 Animation.json 落在哪个库（CNE 原生模组在 preload，我们自己的在 shared），
    // 在 shared 才补前缀。
    if (isAtlas && assetPath.indexOf(':') < 0 && atlasExists('shared:' + assetPath))
    {
      assetPath = 'shared:' + assetPath;
    }

    // 两套偏移体系：
    //   cne（默认）  character 级 x/y 按 CNE 的方向取负（见下面 offsets），每条 anim 的 x/y 原样；
    //   vslice       x/y 弃用，改用 vx/vy（V-Slice 的 offsets），anim 偏移一律归零。
    // 同一份 XML 两套数都写，改 offsetMode 就能换，不用重打资源。
    var offsetMode:Null<String> = attr(root, 'offsetMode');
    var flipOffsets:Bool = attr(root, 'flipOffsets') == 'true';
    var vsliceMode:Bool = (offsetMode == 'vslice');
    var vsliceX:Float = num(root, 'vx', 0);
    var vsliceY:Float = num(root, 'vy', 0);

    // CNE 的 isFlippedOffsets()（Character.hx:236）在「运行时角色类型 != XML isPlayer」时把 x 偏移翻正。
    // CharacterData 层拿不到运行时 characterType，所以这里按 XML 的 isPlayer 走默认（-x），
    // 换位/镜像场景用 flipOffsets="true" 手动翻。

    // CNE 的 Sparrow 图集常把同一张图重复填满整段：bf 的 "BF NOTE RIGHT0015..0061" 坐标与 0014
    // 一模一样，照前缀全取会把 15 帧的动作播成 62 帧，看上去像卡在某个表情上（miss 脸的错觉）。
    // 这里按图集 XML 的真实内容去掉「连续同图」的重复帧，只用去重后的索引。
    var sparrowFrames:Null<SparrowFrames> = isAtlas ? null : loadSparrowFrames(assetPath);

    // atlas 动画按 symbol 名整段取，没有帧区间概念；手写 XML 里符号名常带首尾空格（"GF FEAR "），
    // 这里用 trim 后的名字回查 Animation.json 里的真实符号名，避免动画静默变空。
    var atlasSymbols:Map<String, String> = isAtlas ? loadAtlasSymbols(assetPath) : new Map<String, String>();

    var anims:Array<AnimationData> = [];
    for (node in root.elements())
    {
      if (node.nodeName != 'anim') continue;

      var animName:Null<String> = attr(node, 'name');
      if (animName == null || animName.length == 0) continue;

      var prefix:Null<String> = attr(node, 'anim');
      if (prefix == null || prefix.length == 0) prefix = animName;

      if (isAtlas && prefix != null)
      {
        var trimmed:String = StringTools.trim(prefix);
        prefix = atlasSymbols.exists(trimmed) ? atlasSymbols.get(trimmed) : trimmed;
      }

      // 跟 CNE 一致：只有显式写 loop="true" 才循环，其余一律播一遍停住。
      // CNE 的 idle 也不循环——它靠每 interval 拍重播一次 idle 来「动」。
      var loops:Bool = attr(node, 'loop') == 'true';

      anims.push({
        name: animName,
        prefix: prefix,
        assetPath: null,
        offsets: vsliceMode ? [0.0, 0.0] : [num(node, 'x', 0), num(node, 'y', 0)],
        looped: loops,
        flipX: attr(node, 'flipX') == 'true',
        flipY: attr(node, 'flipY') == 'true',
        frameRate: intAttr(node, 'fps', 24),
        // atlas 的 frameIndices 是「符号内的帧下标」，不是符号序号；CNE 的 indices 是帧区间，
        // 语义不同，硬套只会取空，所以 atlas 一律不传 indices，直接整段播该符号。
        frameIndices: isAtlas ? null : (parseIndices(attr(node, 'indices')) ?? ((sparrowFrames != null) ? lookupFrameIndices(sparrowFrames, prefix) : null)),
        animType: dataAnimType,
        renderType: '',
        atlasSettings: null
      });
    }

    if (anims.length == 0)
    {
      trace('WARN: CNE 角色 XML 里没有任何 <anim>: $id');
      return null;
    }

    // CNE 的 dance() 在同时有 danceLeft+danceRight 时每拍交替播放（Character.hx:170）。
    // 两者指向同一个符号时（gf 常见：都指 "GF Dancing Beat"），V-Slice 的 animation.play
    // 按动画名切换会把播放头重置到第 0 帧，每拍跳一次，看起来就是一卡一卡。
    // 合并成一条循环 idle：播放头连续，观感与 CNE 一致。
    var cneDanceLeft:Null<AnimationData> = null;
    var cneDanceRight:Null<AnimationData> = null;
    var cneHasIdle:Bool = false;
    for (a in anims)
    {
      if (a.name == 'danceLeft')
      {
        cneDanceLeft = a;
      }
      else if (a.name == 'danceRight')
      {
        cneDanceRight = a;
      }
      else if (a.name == 'idle')
      {
        cneHasIdle = true;
      }
    }
    if (cneDanceLeft != null && cneDanceRight != null && !cneHasIdle
      && Std.string(cneDanceLeft.prefix) == Std.string(cneDanceRight.prefix)
      && cneDanceLeft.frameRate == cneDanceRight.frameRate)
    {
      cneDanceLeft.name = 'idle';
      cneDanceLeft.looped = true;
      anims.remove(cneDanceRight);
      trace('[CNE] $id: danceLeft/danceRight 同指 ${cneDanceLeft.prefix}，合并为循环 idle');
    }

    // 排查用：一眼看出这个人物的 XML 到底读到了几条动画、有没有 dance
    var danceMode:String = 'idle';
    for (a in anims)
      if (a.name == 'danceLeft' || a.name == 'danceRight') danceMode = 'danceLeft/Right';
    trace('[CNE] 角色 XML $id: ${anims.length} 条动画, 待机走 $danceMode');

    var startingAnimation:String = 'idle';
    var hasIdle:Bool = false;
    var hasDanceRight:Bool = false;
    for (a in anims)
    {
      if (a.name == 'idle') hasIdle = true;
      if (a.name == 'danceRight') hasDanceRight = true;
    }
    if (!hasIdle) startingAnimation = hasDanceRight ? 'danceRight' : anims[0].name;

    var icon:Null<String> = attr(root, 'icon');
    if (icon == null || icon.length == 0) icon = (sprite != null) ? sprite : id;

    var scale:Float = num(root, 'scale', 1);
    var flip:Bool = attr(root, 'flipX') == 'true';
    var pixel:Bool = attr(root, 'antialiasing') == 'false';
    var holdTime:Float = num(root, 'holdTime', DEFAULT_HOLD_TIME);
    var interval:Float = num(root, 'interval', DEFAULT_INTERVAL);

    // centercam="false"：CNE 用角色左上角当相机焦点（Character.hx:316 getPosition()），
    // V-Slice 固定用 charCenter（BaseCharacter.hx:355），两者差半个角色尺寸。
    // atlas 的尺寸能直接从 Animation.json 的 MD.W/H 拿到，这里静态补偿到 cameraOffsets 上。
    var camOffsetX:Float = num(root, 'camx', 0);
    var camOffsetY:Float = num(root, 'camy', 0);
    // CNE 的默认值不是「居中」，而是 !isAnimate（Character.hx:432）：
    // sparrow（isAnimate=false）取中点，atlas（isAnimate=true）取左上角；XML 显式写 centercam 才覆盖。
    // 之前这里默认 true，导致没写 centercam 的 atlas 角色（QT 的 dad/gf）被当成居中，
    // 相机取景点比 CNE 偏了半个角色尺寸。
    var centercamAttr:Null<String> = attr(root, 'centercam');
    var centeredCam:Bool = (centercamAttr != null) ? (centercamAttr == 'true') : !isAtlas;
    if (!centeredCam && isAtlas)
    {
      var atlasSize:Null<Array<Float>> = loadAtlasSize(assetPath);
      if (atlasSize != null)
      {
        camOffsetX -= atlasSize[0] * 0.5;
        camOffsetY -= atlasSize[1] * 0.5;
      }
    }

    var data:CharacterData = {
      version: CharacterDataParser.CHARACTER_DATA_VERSION,
      name: id,
      renderType: dataRenderType,
      assetPath: assetPath,
      scale: scale,
      healthIcon: {
        id: icon,
        shouldBop: null,
        scale: null,
        flipX: null,
        isPixel: null,
        offsets: null
      },
      death: null,
      // CNE 的 globalOffset 是写进 flixel sprite.offset 的，而且 y 取了负号：
      //   Character.hx:310  offset.set(playerFlip ? globalOffset.x : -globalOffset.x, -globalOffset.y)
      // 所以 XML 里 bf 的 y="350" 在 CNE 是「视觉上移 350」，直接当 V-Slice 的 offsets 会变成下移 350。
      // 这里按 CNE 的方向换算：offsets = [+x, +y]。
      // 人物自成一套坐标：CNE 的 offset 是“绘制减量”，视觉等价于右移 gx、下移 gy，
      // 和 V-Slice 把 globalOffsets 直接加到 x/y 上同向，所以这里取正号。
      offsets: vsliceMode ? [vsliceX, vsliceY] : [(flipOffsets ? -num(root, 'x', 0) : num(root, 'x', 0)), num(root, 'y', 0)],
      cameraOffsets: [camOffsetX, camOffsetY],
      isPixel: pixel,
      danceEvery: interval / STEPS_PER_BEAT,
      singTime: holdTime,
      animations: anims,
      startingAnimation: startingAnimation,
      flipX: flip,
      applyStageMatrix: null,
      atlasSettings: null
    };

    return data;
  }

  static function attr(node:Xml, name:String):Null<String>
  {
    var v:Null<String> = node.get(name);
    if (v == null) return null;
    v = StringTools.trim(v);
    return v.length == 0 ? null : v;
  }

  static function num(node:Xml, name:String, def:Float):Float
  {
    var v:Null<String> = attr(node, name);
    if (v == null) return def;
    var f:Null<Float> = Std.parseFloat(v);
    return (f == null || Math.isNaN(f)) ? def : f;
  }

  static function intAttr(node:Xml, name:String, def:Int):Int
  {
    var v:Null<String> = attr(node, name);
    if (v == null) return def;
    var i:Null<Int> = Std.parseInt(v);
    return i == null ? def : i;
  }

  static function loadSparrowFrames(assetPath:Null<String>):Null<SparrowFrames>
  {
    if (assetPath == null) return null;
    var raw:Null<String> = null;
    try
    {
      raw = Assets.getText(Paths.file('images/${stripLib(assetPath)}.xml', TEXT, libOf(assetPath)));
    }
    catch (e:Dynamic)
    {
      return null;
    }
    if (raw == null) return null;

    try
    {
      var atlasRoot:Xml = Xml.parse(raw).firstElement();
      if (atlasRoot == null) return null;

      var names:Array<String> = [];
      var sigs:Array<String> = [];
      for (sub in atlasRoot.elements())
      {
        if (sub.nodeName != 'SubTexture') continue;
        names.push(sub.get('name') ?? '');
        sigs.push('${sub.get('x')},${sub.get('y')},${sub.get('width')},${sub.get('height')}');
      }
      if (names.length == 0) return null;
      return {names: names, sigs: sigs};
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  // 按 prefix+数字 取帧，返回「数字后缀」数组（不是图集帧号、也不是匹配结果内的位置）：
  // FlxAnimationController.byIndicesHelper 会用 findSpriteFrame(prefix, index, suffix) 反拼名字，
  // 传 5 就去匹配 "BF NOTE LEFT5"（前导零不敏感）。
  // 三件事一起做：
  // 1) 只收「prefix 后面紧跟纯数字」的帧 —— 这样 "BF NOTE LEFT MISS0000" 不会被算进 singLEFT；
  // 2) 按数字排序，图集里的顺序不保证；
  // 3) 压掉连续同图（同一张图铺满整段是 CNE sparrow 的常规做法）。
  // 关键是永远返回数组、不再退回 null：一退回 null 就走 FlxAnimation 的前缀全取，
  // 会顺带把 "…MISS" 帧收进来，播到最后就是 miss 脸。
  static function lookupFrameIndices(f:Null<SparrowFrames>, prefix:String):Null<Array<Int>>
  {
    if (f == null || f.names == null || f.sigs == null) return null;

    var nums:Array<Int> = [];
    var sigs:Array<String> = [];
    for (i in 0...f.names.length)
    {
      var n:Null<String> = f.names[i];
      if (n == null || !n.startsWith(prefix)) continue;
      var rest:String = n.substr(prefix.length);
      // 只收「prefix 后面整段都是数字」的名字，" MISS0001" 这种直接排除
      if (!(~/^[0-9]+$/.match(rest))) continue;
      nums.push(Std.parseInt(rest));
      sigs.push(f.sigs[i]);
    }
    if (nums.length == 0) return null;

    if (nums.length > 1)
    {
      for (a in 1...nums.length)
      {
        var kn:Int = nums[a];
        var ks:String = sigs[a];
        var b:Int = a - 1;
        while (b >= 0 && nums[b] > kn)
        {
          nums[b + 1] = nums[b];
          sigs[b + 1] = sigs[b];
          b--;
        }
        nums[b + 1] = kn;
        sigs[b + 1] = ks;
      }
    }

    var out:Array<Int> = [];
    var last:String = '';
    for (k in 0...nums.length)
    {
      if (k == 0 || sigs[k] != last)
      {
        out.push(nums[k]);
        last = sigs[k];
      }
    }
    return out.length > 0 ? out : null;
  }

  static inline function stripLib(path:Null<String>):Null<String>
  {
    if (path == null) return null;
    return Paths.stripLibrary(path);
  }

  // atlas 的舞台尺寸（Animation.json 里的 MD.W/H），用于 centercam=false 的相机补偿
  static function loadAtlasSize(assetPath:Null<String>):Null<Array<Float>>
  {
    if (assetPath == null) return null;
    var raw:Null<String> = null;
    try
    {
      raw = Assets.getText(Paths.file('images/${stripLib(assetPath)}/Animation.json', TEXT, libOf(assetPath)));
    }
    catch (e:Dynamic)
    {
      return null;
    }
    if (raw == null) return null;

    try
    {
      var parsed:Dynamic = haxe.Json.parse(raw);
      var md:Dynamic = parsed.MD;
      if (md == null || md.W == null || md.H == null) return null;
      return [md.W, md.H];
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  // 返回 null 表示「别指定库，让 Paths 自己按 currentLevel → shared → preload 探测」。
  // 这点很关键：写死 'preload' 会关掉 shared 回退，CNE 模组放在 shared/images 下的
  // sparrow xml / png 就一个都读不到（bf 的 62 帧 miss 脸就是这条路走出来的）。
  static function libOf(path:Null<String>):Null<String>
  {
    if (path == null) return null;
    var idx:Int = path.indexOf(':');
    return idx >= 0 ? path.substr(0, idx) : null;
  }

  // atlas 资源存在性：必须按「库 + images/路径」查。
  // 之前带库分支拼的是 assets/<rest>（少了 images/，还没有库前缀），shared 里的图集永远查不到，
  // 结果 cne-gf 被判成 sparrow，最后在 Paths.getAnimateAtlas 抛 No Animation.json。
  static function atlasExists(assetPath:String):Bool
  {
    var idx:Int = assetPath.indexOf(':');
    if (idx >= 0)
    {
      var lib:String = assetPath.substr(0, idx);
      var rest:String = Paths.stripLibrary(assetPath);
      return atlasIn(lib, rest) || atlasIn('shared', rest);
    }
    return atlasIn('preload', assetPath) || atlasIn('shared', assetPath);
  }

  static function atlasIn(lib:String, rest:String):Bool
  {
    try
    {
      return Assets.exists(Paths.file('images/$rest/Animation.json', AssetType.TEXT, lib));
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  // Animation.json 里的符号名表：trim 后的名 → 真实名
  static function loadAtlasSymbols(assetPath:Null<String>):Map<String, String>
  {
    var out:Map<String, String> = new Map<String, String>();
    if (assetPath == null) return out;

    var raw:Null<String> = null;
    try
    {
      raw = Assets.getText(Paths.file('images/${stripLib(assetPath)}/Animation.json', TEXT, libOf(assetPath)));
    }
    catch (e:Dynamic)
    {
      return out;
    }
    if (raw == null) return out;

    try
    {
      var parsed:Dynamic = haxe.Json.parse(raw);
      var sd:Dynamic = parsed.SD;
      if (sd == null || sd.S == null) return out;
      for (sym in cast(sd.S, Array<Dynamic>))
      {
        var name:Dynamic = sym.SN;
        if (name == null) continue;
        var s:String = Std.string(name);
        out.set(StringTools.trim(s), s);
      }
    }
    catch (e:Dynamic) {}

    return out;
  }

  // CNE 的 indices="0..14" / "0,2,4" 帧区间 → V-Slice 的 frameIndices（atlas 图集按 symbol 取帧区间）
  static function parseIndices(v:Null<String>):Null<Array<Int>>
  {
    if (v == null) return null;
    var out:Array<Int> = [];
    for (part in v.split(','))
    {
      var p:String = StringTools.trim(part);
      if (p.length == 0) continue;
      var dots:Int = p.indexOf('..');
      if (dots >= 0)
      {
        var a:Null<Int> = Std.parseInt(p.substr(0, dots));
        var b:Null<Int> = Std.parseInt(p.substr(dots + 2));
        if (a == null || b == null) continue;
        var lo:Int = cast ((a < b) ? a : b);
        var hi:Int = cast ((a < b) ? b : a);
        for (i in lo...(hi + 1)) out.push(i);
      }
      else
      {
        var n:Null<Int> = Std.parseInt(p);
        if (n != null) out.push(n);
      }
    }
    return out.length == 0 ? null : out;
  }
}