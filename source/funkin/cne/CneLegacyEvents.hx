package funkin.cne;

/**
 * CNE 内置事件在 V-Slice 上的解释器。
 *
 * CNE 事件格式：{ t: Float, e: String, v: { value1, value2, ... } }
 * 转换器（cne2vslice）保证 v 里按参数顺序生成 value1..n，因此这里只按名字分发。
 *
 * 这个类不 import flixel / funkin 任何类型，只有 CneEventContext 接口，
 * 可以直接在 haxe interp 下用假实现跑回归（tools/cne2vslice/test）。
 */
class CneLegacyEvents
{
  /** CNE 事件名白名单，用于转换阶段的告警与运行时统计。 */
  public static final KNOWN_EVENTS:Array<String> = [
    "Camera Movement", "Camera Zoom", "Add Camera Zoom", "Camera Position", "Camera Flashe", "Camera Flash",
    "Camera Bop", "Camera Modulo Change", "BPM Change", "Time Signature Change", "Alt Animation Toggle",
    "Character Change", "Play Animation", "Scroll Speed Change", "Set GF Speed", "Hey!", "Screen Shake",
    "Kill Henchmen", "Trigger BG Ghouls", "Dadbattle Spotlight", "Philly Glow", "BG Freaks Expression",
    "Hscript Call", "HScript Call"
  ];

  /**
   * 解释一条事件。
   * @return true 表示已识别并处理；false 表示未知事件（已转发给 ctx.unknownEvent）。
   */
  public static function apply(eventName:String, values:Dynamic, ctx:CneEventContext):Bool
  {
    if (eventName == null) return false;

    switch (eventName)
    {
      case "Camera Movement":
        ctx.focusCamera(number(values, 1, 0) >= 1);
        return true;

      case "BPM Change":
        ctx.setBpm(number(values, 1, 0));
        return true;

      case "Time Signature Change":
        ctx.setTimeSignature(Std.int(number(values, 1, 4)), Std.int(number(values, 2, 4)));
        return true;

      case "Alt Animation Toggle":
        ctx.setAltAnimation(number(values, 1, 0) >= 1, Std.int(number(values, 2, 0)));
        return true;

      case "Character Change" | "Character Swap":
      {
        var target = text(values, 1, "dad");
        var characterId = text(values, 2, "");
        if (characterId != "") ctx.swapCharacter(target, characterId);
        return true;
      }

      // V-Slice 侧没有等价实现的内置事件：记录下来，交给 CneLegacyModule 的兜底逻辑
      case "Camera Zoom" | "Add Camera Zoom" | "Camera Position" | "Camera Flash" | "Camera Flashe" | "Camera Bop"
        | "Camera Modulo Change" | "Play Animation" | "Scroll Speed Change" | "Set GF Speed" | "Hey!" | "Screen Shake"
        | "Kill Henchmen" | "Trigger BG Ghouls" | "Dadbattle Spotlight" | "Philly Glow" | "BG Freaks Expression"
        | "Hscript Call" | "HScript Call":
        ctx.unknownEvent(eventName, values);
        return false;

      default:
        ctx.unknownEvent(eventName, values);
        return false;
    }
  }

  /**
   * 舞台节点的 onbeat 行为：step 命中 beatInterval 的整数倍时让道具跳舞。
   * CNE 用 beatInterval（单位：拍，支持小数）配合 beatOffset。
   */
  public static function shouldDance(currentBeat:Float, beatInterval:Float, beatOffset:Int = 0):Bool
  {
    if (beatInterval <= 0) return false;
    var phase = (currentBeat - beatOffset) / beatInterval;
    // 允许 1e-3 的浮点误差，避免 0.25 精度下漏拍
    return Math.abs(phase - Math.round(phase)) < 1e-3;
  }

  static function number(values:Dynamic, index:Int, fallback:Float):Float
  {
    if (values == null) return fallback;
    var raw:Dynamic = Reflect.field(values, "value" + index);
    if (raw == null) return fallback;
    if (Std.isOfType(raw, String)) return Std.parseFloat(cast raw);
    if (Std.isOfType(raw, Bool)) return cast(raw, Bool) ? 1.0 : 0.0;
    return cast(raw, Float);
  }

  static function text(values:Dynamic, index:Int, fallback:String):String
  {
    if (values == null) return fallback;
    var raw:Dynamic = Reflect.field(values, "value" + index);
    if (raw == null) return fallback;
    return Std.string(raw);
  }
}