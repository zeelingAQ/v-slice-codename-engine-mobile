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
   * `assets/data/cne/stages/` 下所有舞台 XML 的 id。
   * `StageRegistry` 用它把「只有 XML、没有 JSON」的 CNE 舞台补注册进来。
   */
  public static function listIds():Array<String>
  {
    return funkin.util.assets.DataAssets.listDataFilesInPath('cne/stages/', '.xml');
  }

  /**
   * 舞台 id 对应的 CNE XML 是否存在：`assets/data/cne/stages/<id>.xml`。
   * 舞台 id 就是歌曲 metadata 里的 `playData.stage`（CNE 的舞台名）。
   */
  public static function existsFor(id:String):Bool
  {
    if (id == null || id.length == 0) return false;
    return Assets.exists(Paths.xml('cne/stages/' + id), AssetType.TEXT);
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

    var path:String = Paths.xml('cne/stages/' + id);
    if (!Assets.exists(path, AssetType.TEXT)) return false;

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

    // 角色坐标与相机偏移
    for (node in root.elements())
    {
      var tag:String = node.nodeName.toLowerCase();
      if (!CHAR_TAGS.contains(tag)) continue;

      switch (tag)
      {
        case 'boyfriend' | 'bf':
          applyChar(data, 'bf', node);
        case 'dad' | 'opponent':
          applyChar(data, 'dad', node);
        case 'girlfriend' | 'gf':
          applyChar(data, 'gf', node);
        default:
      }
    }

    // 道具：按 XML 里的出现顺序重建，坐标/缩放/滚动/翻转全部取 XML 原值
    var folder:String = readStr(root, 'folder');
    if (folder == null) folder = '';

    var rebuilt:Array<StageDataProp> = [];
    for (node in root.elements())
    {
      var tag:String = node.nodeName.toLowerCase();
      if (tag != 'sprite' && tag != 'spr' && tag != 'sparrow') continue;

      var propName:Null<String> = readStr(node, 'name');
      var image:Null<String> = readStr(node, 'sprite');
      if (propName == null || image == null) continue;

      var prop:StageDataProp = findByName(data.props, propName);
      if (prop == null)
      {
        prop = makeProp('cne/stages/' + folder + image, rebuilt.length);
      }
      prop.name = propName;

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
   * `character.alpha = stageCharData.angle`），cpp 目标读到 null 就是
   * `Null Object Reference`。纯 XML 舞台没有 JSON 帮忙填默认值，所以这里必须补满。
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

  static function applyChar(data:StageData, side:String, node:Xml):Void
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
    var cne:Dynamic = Reflect.field(data, 'cne');
    if (cne == null)
    {
      cne = {};
      Reflect.setField(data, 'cne', cne);
    }
    Reflect.setField(cne, 'positionBasis', 'cne');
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