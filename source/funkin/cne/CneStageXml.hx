package funkin.cne;

import funkin.Paths;
import funkin.data.stage.StageData;
import funkin.data.stage.StageData.StageDataProp;
import haxe.ds.Either;
import openfl.utils.AssetType;
import openfl.utils.Assets;

/**
 * 以 CNE 的舞台 XML（`<!DOCTYPE codename-engine-stage>`）作为舞台的唯一数据源。
 *
 * V-Slice 的舞台数据是 JSON，转换器只能做“尽量对齐”的搬运；而 CNE 的 XML 里
 * 才是真正的原始值：道具的 x/y/scale/scroll/flip/alpha/angle、角色的 x/y 与
 * camxoffset/camyoffset、舞台的 zoom。这里在 Stage 构造时直接把 XML 读进来，
 * 覆盖掉 JSON 里的同名数据，后续 buildStage / addCharacter 完全按 CNE 的语义走。
 *
 * 判定入口：舞台 id（歌曲 metadata 的 `playData.stage`）在同目录下有同名 XML
 * （`assets/data/cne/stages/<id>.xml`）。没有 XML 的舞台一行都不改。
 */
class CneStageXml
{

  static var CHAR_TAGS:Array<String> = ['boyfriend', 'bf', 'dad', 'opponent', 'girlfriend', 'gf'];

  /**
   * 列出所有带 CNE XML 的舞台 id：`assets/data/cne/stages/*.xml`。
   * 用于把这些「只有 XML、没有 JSON」的舞台补注册进 StageRegistry。
   */
  public static function listIds():Array<String>
  {
    var ids:Array<String> = [];
    // 同时扫 V-Slice 侧的 data/cne/stages 和 CNE 原生的 data/stages，移植模组时不用搬文件。
    for (dir in ['cne/stages/', 'stages/'])
    {
      for (id in funkin.util.assets.DataAssets.listDataFilesInPath(dir, '.xml'))
      {
        if (!ids.contains(id)) ids.push(id);
      }
    }
    return ids;
  }

  /**
   * 舞台 id 对应的 CNE XML 是否存在：`assets/data/cne/stages/<id>.xml`。
   * 舞台 id 就是歌曲 metadata 里的 `playData.stage`（CNE 的舞台名）。
   */
  // 舞台同样支持 CNE 原生路径：data/stages/<name>.xml 可以直接用，不用复制到 data/cne/stages。
  static function findXml(id:String):Null<String>
  {
    if (id == null || id.length == 0) return null;
    for (dir in ['cne/stages', 'stages'])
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

  /**
   * 只有 XML、没有 JSON 的舞台：直接建一份空的舞台数据，再用 XML 填满。
   */
  public static function buildFor(id:String):Null<StageData>
  {
    if (!existsFor(id)) return null;
    var data:StageData = new StageData();
    data.name = id;
    if (!applyTo(id, data)) return null;
    return data;
  }

  /**
   * 把 CNE XML 的内容写回舞台数据。返回 true 表示确实读到了 XML。
   */
  public static function applyTo(id:String, data:StageData):Bool
  {
    if (!funkin.Preferences.cneCompat) return false;
    if (id == null || data == null) return false;

    var path:String = findXml(id);
    if (path == null) return false;

    var text:String = Assets.getText(path);
    if (text == null) return false;

    var root:Xml = null;
    try
    {
      root = Xml.parse(text).firstElement();
    }
    catch (e:Dynamic)
    {
      return false;
    }
    if (root == null) return false;

    // 舞台缩放（CNE 的 zoom 就是相机默认缩放）
    var zoom:Null<Float> = readFloat(root, 'zoom');
    if (zoom != null) data.cameraZoom = zoom;

    // 画层顺序：CNE 是按 XML 里的出现顺序往舞台上塞对象的，
    // 所以「角色站在几个道具之后」就等于它的 zIndex。
    // 不排这个的话，角色会停在默认 zIndex=0，被 bg / fg / tv 这些道具整片盖住。
    var zCursor:Int = 0;
    var charZ:Map<String, Int> = new Map<String, Int>();
    var propZ:Map<String, Int> = new Map<String, Int>();
    for (node in root.elements())
    {
      var tag:String = node.nodeName.toLowerCase();
      if (CHAR_TAGS.contains(tag))
      {
        charZ.set(charSide(tag), zCursor++);
      }
      else if (tag == 'character' || tag == 'char')
      {
        var cname:Null<String> = readStr(node, 'name');
        if (cname != null) charZ.set('char:' + cname.toLowerCase(), zCursor++);
      }
      else if (tag == 'sprite' || tag == 'spr' || tag == 'sparrow')
      {
        var pname:Null<String> = readStr(node, 'name');
        if (pname != null && !propZ.exists(pname)) propZ.set(pname, zCursor++);
      }
    }

    // 角色坐标与相机偏移
    for (node in root.elements())
    {
      var tag:String = node.nodeName.toLowerCase();
      if (!CHAR_TAGS.contains(tag)) continue;

      var side:String = charSide(tag);
      applyChar(data, side, node, charZ.exists(side) ? charZ.get(side) : 0);
    }

    // `<character name="QT"/>`：按**角色 id** 放的锚点。
    // CNE 的 getCharPos() 先查 characterPoses[角色id]，查不到才退回角色槽，
    // 所以这一轮放在角色槽之后跑，命中就覆盖。
    for (node in root.elements())
    {
      var tag:String = node.nodeName.toLowerCase();
      if (tag != 'character' && tag != 'char') continue;

      var charId:Null<String> = readStr(node, 'name');
      if (charId == null) continue;

      var side:Null<String> = sideForCharacterId(charId);
      if (side == null)
      {
        trace('[CNE] 舞台锚点 <character name="$charId"> 对不上当前歌曲的任何角色，忽略');
        continue;
      }

      var key:String = 'char:' + charId.toLowerCase();
      applyChar(data, side, node, charZ.exists(key) ? charZ.get(key) : 0);
    }

    // 道具：按 XML 里的出现顺序重建，坐标/缩放/滚动/翻转全部取 XML 原值
    var folder:String = readStr(root, 'folder');
    if (folder == null) folder = '';
    if (folder.length > 0 && !folder.endsWith('/')) folder += '/';
    // 资源双布局：优先 `shared/images/cne/<folder><sprite>`（我们自己搬过来的那份），
    // 找不到就直接用 CNE 原生的 `images/<folder><sprite>`，这样移植原版模组不用改路径。

    var rebuilt:Array<StageDataProp> = [];
    for (node in root.elements())
    {
      var tag:String = node.nodeName.toLowerCase();
      if (tag != 'sprite' && tag != 'spr' && tag != 'sparrow') continue;

      var propName:Null<String> = readStr(node, 'name');
      var image:Null<String> = readStr(node, 'sprite');
      if (propName == null || image == null) continue;

      var zIndex:Int = propZ.exists(propName) ? propZ.get(propName) : rebuilt.length;
      var prop:StageDataProp = findByName(data.props, propName);
      if (prop == null)
      {
        prop = makeProp(resolveAssetPath(folder, image), zIndex);
      }
      prop.name = propName;
      prop.zIndex = zIndex;

      var px:Null<Float> = readFloat(node, 'x');
      var py:Null<Float> = readFloat(node, 'y');
      prop.position = [px == null ? 0.0 : px, py == null ? 0.0 : py];

      var scale:Null<Float> = readFloat(node, 'scale');
      var scaleX:Null<Float> = readFloat(node, 'scalex');
      var scaleY:Null<Float> = readFloat(node, 'scaley');
      if (scaleX != null || scaleY != null)
      {
        var sx:Float = scaleX != null ? scaleX : (scale != null ? scale : 1.0);
        var sy:Float = scaleY != null ? scaleY : (scale != null ? scale : 1.0);
        prop.scale = Right([sx, sy]);
      }
      else if (scale != null)
      {
        prop.scale = Left(scale);
      }

      var scroll:Null<Float> = readFloat(node, 'scroll');
      var scrollX:Null<Float> = readFloat(node, 'scrollx');
      var scrollY:Null<Float> = readFloat(node, 'scrolly');
      var baseScroll:Array<Float> = prop.scroll == null ? [1.0, 1.0] : prop.scroll;
      var fx:Float = baseScroll[0];
      var fy:Float = baseScroll[1];
      if (scroll != null)
      {
        fx = scroll;
        fy = scroll;
      }
      if (scrollX != null) fx = scrollX;
      if (scrollY != null) fy = scrollY;
      prop.scroll = [fx, fy];

      var alpha:Null<Float> = readFloat(node, 'alpha');
      if (alpha != null) prop.alpha = alpha;

      var angle:Null<Float> = readFloat(node, 'angle');
      if (angle != null) prop.angle = angle;

      var flipX:Null<Bool> = readBool(node, 'flip');
      if (flipX == null) flipX = readBool(node, 'flipX');
      if (flipX != null) prop.flipX = flipX;

      var flipY:Null<Bool> = readBool(node, 'flipY');
      if (flipY != null) prop.flipY = flipY;

      var blend:Null<String> = readStr(node, 'blend');
      if (blend != null) prop.blend = blend;

      // 图集道具：CNE 里这类 sprite 旁边放一份同名 .xml（Sparrow 图集），
      // 没有 type="none" 的会被当成动画播；带 type="none" 的才是静态图。
      // 不处理的话，整张 spritesheet 会被当成一张图铺在背景上（雪花/灯效糊成一片）。
      var animType:Null<String> = readStr(node, 'type');
      var isStatic:Bool = animType == 'none';
      if (isStatic)
      {
        // 静态图：清掉可能从默认舞台数据里继承来的动画，否则会去加载不存在的图集
        prop.animations = [];
        prop.startingAnimation = null;
      }
      else
      {
        // 图集 XML 跟 png 同级：和 resolveAssetPath 一样做双布局探测
        var atlasText:Null<String> = readText(Paths.file('images/cne/' + folder + image + '.xml', AssetType.TEXT));
        if (atlasText == null)
        {
          atlasText = readText(Paths.file('images/' + folder + image + '.xml', AssetType.TEXT));
        }
        if (atlasText != null)
        {
          var prefix:Null<String> = framePrefix(atlasText);
          if (prefix != null)
          {
            prop.animations = [{
              name: prefix,
              prefix: prefix,
              assetPath: null,
              offsets: [0.0, 0.0],
              looped: true,
              flipX: false,
              flipY: false,
              frameRate: 24,
              frameIndices: null,
              animType: 'framelabel',
              renderType: '',
              atlasSettings: null
            }];
            prop.startingAnimation = prefix;
            prop.animType = 'sparrow';
            var fps:Null<Float> = readFloat(node, 'fps');
            if (fps != null) prop.animations[0].frameRate = Std.int(fps);
          }
        }
      }

      rebuilt.push(prop);
    }

    if (rebuilt.length > 0) data.props = rebuilt;

    markBasisCne(data);
    fillCharDefaults(data);
    return true;
  }

  /**
   * `new StageData()` 的 `makeDefaultCharacters()` 只给 characters 填了
   * zIndex / scale / position / cameraOffsets，`scroll` / `alpha` / `angle` 都是 null。
   * `Stage.addCharacter()` 里这几个字段是按非 Null 的 Float / Array 直接用的
   * （`character.scrollFactor.x = stageCharData.scroll[0]`、
   * `character.alpha = stageCharData.alpha`、`character.angle = stageCharData.angle`），
   * cpp 目标读到 null 就抛 `Null Object Reference`。纯 XML 舞台没有 JSON 兜默认值，
   * 所以这里必须补满。
   */
  static function fillCharDefaults(data:StageData):Void
  {
    if (data.characters == null) return;
    fillCharOne(data.characters.bf, [770.0, 100.0], [-100.0, -100.0]);
    fillCharOne(data.characters.dad, [100.0, 100.0], [100.0, -100.0]);
    fillCharOne(data.characters.gf, [400.0, 130.0], [0.0, 0.0]);
  }

  static function fillCharOne(c:Dynamic, defPos:Array<Float>, defCam:Array<Float>):Void
  {
    if (c == null) return;
    // 用 Reflect 判 null：这几个字段在 cpp 上被包成 Float/Array，直接 `== null` 不可靠。
    if (Reflect.field(c, 'position') == null) Reflect.setField(c, 'position', defPos);
    if (Reflect.field(c, 'cameraOffsets') == null) Reflect.setField(c, 'cameraOffsets', defCam);
    if (Reflect.field(c, 'scroll') == null) Reflect.setField(c, 'scroll', [1.0, 1.0]);
    if (Reflect.field(c, 'scale') == null) Reflect.setField(c, 'scale', 1.0);
    if (Reflect.field(c, 'alpha') == null) Reflect.setField(c, 'alpha', 1.0);
    if (Reflect.field(c, 'angle') == null) Reflect.setField(c, 'angle', 0.0);
  }

  /**
   * 把一个角色 id 换成 V-Slice 的三个槽位之一。
   * 只认当前歌曲 `playData.characters` 里的 player / opponent / girlfriend，
   * 因为 V-Slice 的舞台只有 bf / dad / gf 三个位置。
   */
  static function sideForCharacterId(charId:String):Null<String>
  {
    var chars:Dynamic = null;
    try
    {
      var ps = funkin.play.PlayState.instance;
      if (ps != null && ps.currentChart != null) chars = ps.currentChart.characters;
    }
    catch (e:Dynamic) {}

    if (chars == null) return null;

    var target:String = charId.toLowerCase();
    var player:Null<String> = Reflect.field(chars, 'player');
    var opponent:Null<String> = Reflect.field(chars, 'opponent');
    var girlfriend:Null<String> = Reflect.field(chars, 'girlfriend');

    if (player != null && player.toLowerCase() == target) return 'bf';
    if (opponent != null && opponent.toLowerCase() == target) return 'dad';
    if (girlfriend != null && girlfriend.toLowerCase() == target) return 'gf';
    return null;
  }

  static function charSide(tag:String):String
  {
    return switch (tag)
    {
      case 'boyfriend' | 'bf': 'bf';
      case 'dad' | 'opponent': 'dad';
      default: 'gf';
    }
  }

  static function applyChar(data:StageData, side:String, node:Xml, zIndex:Int):Void
  {
    if (data.characters == null) return;

    var charData:funkin.data.stage.StageData.StageDataCharacter = switch (side)
    {
      case 'bf': data.characters.bf;
      case 'dad': data.characters.dad;
      default: data.characters.gf;
    }
    if (charData == null) return;

    var x:Null<Float> = readFloat(node, 'x');
    var y:Null<Float> = readFloat(node, 'y');
    // CNE 的默认锚点：bf 770,100 / dad 100,100 / gf 400,130
    var def:Array<Float> = switch (side)
    {
      case 'bf': [770.0, 100.0];
      case 'dad': [100.0, 100.0];
      default: [400.0, 130.0];
    }
    charData.position = [x == null ? def[0] : x, y == null ? def[1] : y];
    charData.zIndex = zIndex;

    var camX:Null<Float> = readFloat(node, 'camxoffset');
    var camY:Null<Float> = readFloat(node, 'camyoffset');
    charData.cameraOffsets = [camX == null ? 0.0 : camX, camY == null ? 0.0 : camY];

    var scale:Null<Float> = readFloat(node, 'scale');
    if (scale != null) charData.scale = scale;

    var alpha:Null<Float> = readFloat(node, 'alpha');
    if (alpha != null) charData.alpha = alpha;

    var angle:Null<Float> = readFloat(node, 'angle');
    if (angle != null) charData.angle = angle;
  }

  /**
   * 打了 cne 标记之后，坐标按“精灵左上角”解释（见 CneStageBinder）。
   */
  static function markBasisCne(data:StageData):Void
  {
    // 背景/人物分两套坐标系：道具的 <sprite x y> 本来就是屏幕绝对左上角，
    // V-Slice 的 prop.position 也按左上角放，两边语义一致，原样保留即可；
    // 人物则交给 V-Slice 自己的 feet 体系（舞台 position 当脚底，角色 XML 的 x/y 当视觉位移），
    // 所以这里只标记 vslice，CneStageBinder 不会对角色做 origin 换算。
    var cne:Dynamic = Reflect.field(data, 'cne');
    if (cne == null)
    {
      cne = {};
      Reflect.setField(data, 'cne', cne);
    }
    Reflect.setField(cne, 'positionBasis', 'vslice');
  }

  // 舞台资源键：cne/ 前缀那份优先，没有就退回 CNE 原生的 <folder><sprite>
  static function resolveAssetPath(folder:String, image:String):String
  {
    var prefixed:String = 'cne/' + folder + image;
    if (Assets.exists(Paths.image(prefixed), AssetType.IMAGE)) return prefixed;
    return folder + image;
  }

  static function findByName(props:Array<StageDataProp>, name:String):Null<StageDataProp>
  {
    if (props == null) return null;
    for (prop in props)
    {
      if (prop != null && prop.name == name) return prop;
    }
    return null;
  }

  /**
   * 从 Sparrow 图集 XML 里取帧名前缀（去掉结尾的数字）。
   * `static anim0000` / `static anim0001` → `static anim`。
   */
  static function framePrefix(xmlText:String):Null<String>
  {
    var root:Xml = null;
    try
    {
      root = Xml.parse(xmlText).firstElement();
    }
    catch (e:Dynamic)
    {
      return null;
    }
    if (root == null) return null;

    for (node in root.elements())
    {
      if (node.nodeName != 'SubTexture') continue;
      var name:Null<String> = node.get('name');
      if (name == null) continue;
      var i:Int = name.length;
      while (i > 0 && name.charCodeAt(i - 1) >= 48 && name.charCodeAt(i - 1) <= 57)
        i--;
      if (i <= 0) continue;
      return name.substr(0, i);
    }
    return null;
  }

  static function readText(path:String):Null<String>
  {
    if (path == null) return null;
    if (!Assets.exists(path, AssetType.TEXT)) return null;
    return Assets.getText(path);
  }

  static function makeProp(assetPath:String, zIndex:Int):StageDataProp
  {
    return {
      assetPath: assetPath,
      position: [0.0, 0.0],
      zIndex: zIndex,
      isPixel: false,
      flipX: false,
      flipY: false,
      scale: Left(1.0),
      alpha: 1.0,
      danceEvery: 0.0,
      scroll: [1.0, 1.0],
      animations: [],
      startingAnimation: null,
      animType: 'sparrow',
      angle: 0.0,
      blend: '',
      color: '#FFFFFF',
      atlasSettings: null
    };
  }

  static function readStr(node:Xml, att:String):Null<String>
  {
    var value:String = node.get(att);
    return value == null ? null : value;
  }

  static function readFloat(node:Xml, att:String):Null<Float>
  {
    var value:String = node.get(att);
    if (value == null) return null;
    var parsed:Null<Float> = Std.parseFloat(value);
    return parsed;
  }

  static function readBool(node:Xml, att:String):Null<Bool>
  {
    var value:String = node.get(att);
    if (value == null) return null;
    return value.toLowerCase() == 'true';
  }
}