package funkin.cne;

import funkin.data.stage.StageData;

/**
 * 舞台数据里 CNE 余量的运行期接缝。
 *
 * 转换器只负责把 CNE 的原值原样带过来，并标记 positionBasis。
 * 真正的坐标换算必须放在运行期，因为角色锚点（characterOrigin）来自角色数据，
 * 转换阶段拿不到。
 *
 *   basis = "cne"   : CNE 的 x/y 是精灵左上角，V-Slice 的 position 是脚下锚点，
 *                     所以 position = [raw.x + origin.x, raw.y + origin.y]
 *   basis = "vslice": 原值就是 feet 锚点，直接使用（XML 头没有声明 CNE 的情况）
 */
class CneStageBinder
{
  public static inline var BASIS_CNE = "cne";
  public static inline var BASIS_VSLICE = "vslice";

  public static function getPositionBasis(stage:StageData):String
  {
    var cne:Dynamic = Reflect.field(stage, "cne");
    if (cne == null) return BASIS_VSLICE;

    var basis:Dynamic = Reflect.field(cne, "positionBasis");
    if (basis == null) return BASIS_VSLICE;

    var value = Std.string(basis).toLowerCase();
    return value == BASIS_CNE ? BASIS_CNE : BASIS_VSLICE;
  }

  /**
   * 把舞台数据里的角色坐标换算成 V-Slice 的 feet 锚点坐标。
   */
  public static function resolveCharacterPosition(stage:StageData, charData:StageDataCharacter, originX:Float, originY:Float):Array<Float>
  {
    var position:Array<Float> = charData.position;
    if (getPositionBasis(stage) != BASIS_CNE) return [position[0], position[1]];

    // CNE 的原值可能被写进 cne.rawPosition，缺省时以 position 为准
    var rawX = position[0];
    var rawY = position[1];
    var cne:Dynamic = Reflect.field(charData, "cne");
    if (cne != null)
    {
      var raw:Dynamic = Reflect.field(cne, "rawPosition");
      if (raw != null && raw.length >= 2)
      {
        rawX = raw[0];
        rawY = raw[1];
      }
    }

    return [rawX + originX, rawY + originY];
  }

  /**
   * 舞台缩放对相机的影响：CNE 的 zoom 直接就是默认相机缩放，V-Slice 用 cameraZoom 表达，
   * 这里只做一次范围保护，避免 0 或负数把相机锁死。
   */
  public static function resolveCameraZoom(stage:StageData):Float
  {
    var zoom = stage.cameraZoom == null ? 1.0 : stage.cameraZoom;
    if (zoom <= 0.0) return 1.0;
    return zoom;
  }

  /**
   * 读出 CNE 侧独有的相机起点（V-Slice 的 StageData 没有这个字段）。
   */
  public static function getCameraStart(stage:StageData):Array<Float>
  {
    var cne:Dynamic = Reflect.field(stage, "cne");
    if (cne == null) return [0, 0];

    var start:Dynamic = Reflect.field(cne, "cameraStart");
    if (start == null || start.length < 2) return [0, 0];
    return [start[0], start[1]];
  }

  /**
   * 取某个道具的 CNE 余量（beatInterval / zoomFactor / memoryTier 等）。
   */
  public static function getPropExtras(prop:StageDataProp):Dynamic
  {
    return Reflect.field(prop, "cne");
  }

  /**
   * CNE 的 zoomFactor 是 "随相机缩放的程度"，V-Slice 没有对应字段。
   * zoomFactor = 0 表示完全不吃相机缩放（远景），1 表示正常跟随。
   * 用 scrollFactor 只能近似，因此这里给出显式的近似值，方便脚本层覆盖。
   */
  public static function approximateScrollFromZoomFactor(scroll:Array<Float>, zoomFactor:Float):Array<Float>
  {
    if (zoomFactor >= 1.0) return [scroll[0], scroll[1]];
    var factor = Math.max(0.0, zoomFactor);
    return [scroll[0] * factor, scroll[1] * factor];
  }
}