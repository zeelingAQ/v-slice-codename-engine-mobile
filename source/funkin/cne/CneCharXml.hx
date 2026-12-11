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
class CneCharXml
{
  static inline var DEFAULT_HOLD_TIME:Float = 4;
  static inline var DEFAULT_INTERVAL:Float = 4;
  static inline var STEPS_PER_BEAT:Float = 4;

  public static function existsFor(id:String):Bool
  {
    if (id == null || id.length == 0) return false;
    return Assets.exists(Paths.xml('cne/characters/' + id), AssetType.TEXT);
  }

  public static function buildFor(id:String):Null<CharacterData>
  {
    if (!funkin.Preferences.cneCompat) return null;
    if (!existsFor(id)) return null;

    var text:String = Assets.getText(Paths.xml('cne/characters/' + id));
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
    var isAtlas:Bool = (charType == 'animateatlas');
    var dataRenderType:CharacterRenderType = isAtlas ? CharacterRenderType.AnimateAtlas : CharacterRenderType.Sparrow;
    var dataAnimType:String = isAtlas ? 'symbol' : 'framelabel';

    // 两套偏移体系：
    //   cne（默认）  x/y + 每条 anim 的 x/y 全部照 CNE 数值直接用；
    //   vslice       x/y 弃用，改用 vx/vy（V-Slice 的 offsets），anim 偏移一律归零。
    // 同一份 XML 两套数都写，改 offsetMode 就能换，不用重打资源。
    var offsetMode:Null<String> = attr(root, 'offsetMode');
    var vsliceMode:Bool = (offsetMode == 'vslice');
    var vsliceX:Float = num(root, 'vx', 0);
    var vsliceY:Float = num(root, 'vy', 0);

    var anims:Array<AnimationData> = [];
    for (node in root.elements())
    {
      if (node.nodeName != 'anim') continue;

      var animName:Null<String> = attr(node, 'name');
      if (animName == null || animName.length == 0) continue;

      var prefix:Null<String> = attr(node, 'anim');
      if (prefix == null || prefix.length == 0) prefix = animName;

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
        frameIndices: parseIndices(attr(node, 'indices')),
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
      offsets: vsliceMode ? [vsliceX, vsliceY] : [num(root, 'x', 0), num(root, 'y', 0)],
      cameraOffsets: [num(root, 'camx', 0), num(root, 'camy', 0)],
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