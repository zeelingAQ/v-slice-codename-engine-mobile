package;

import funkin.cne.CneEventContext;
import funkin.cne.CneLegacyEvents;
import funkin.cne.CneStageBinder;
import funkin.data.stage.StageData;

/**
 * 纯逻辑回归：CNE 事件解释 + 舞台坐标偏差换算。
 * 不依赖 flixel，可直接 interp 跑。
 */
class TestCne
{
  static var failures:Int = 0;

  static function check(label:String, condition:Bool):Void
  {
    if (condition)
      Sys.println("  ok   " + label);
    else
    {
      failures++;
      Sys.println("  FAIL " + label);
    }
  }

  static function main():Void
  {
    var ctx = new FakeContext();

    Sys.println("[events]");
    check("Camera Movement(1) -> 玩家视角", CneLegacyEvents.apply("Camera Movement", {value1: 1}, ctx) && ctx.cameraOnPlayer == true);
    check("Camera Movement(0) -> 对手视角", CneLegacyEvents.apply("Camera Movement", {value1: 0}, ctx) && ctx.cameraOnPlayer == false);
    check("BPM Change(180)", CneLegacyEvents.apply("BPM Change", {value1: 180}, ctx) && ctx.bpm == 180);
    check("Time Signature Change(3,4)", CneLegacyEvents.apply("Time Signature Change", {value1: 3, value2: 4}, ctx) && ctx.timeSig == "3/4");
    check("Alt Animation Toggle", CneLegacyEvents.apply("Alt Animation Toggle", {value1: 1, value2: 0}, ctx) && ctx.alt == true);
    check("Character Change 保留参数", CneLegacyEvents.apply("Character Change", {value1: "dad", value2: "pico"}, ctx) && ctx.swapped == "dad:pico");

    var handled = CneLegacyEvents.apply("Philly Glow", {value1: 1}, ctx);
    check("未知事件不吞掉", !handled && ctx.unknown == "Philly Glow");

    Sys.println("[dance]");
    check("beat 4 / interval 1", CneLegacyEvents.shouldDance(4, 1));
    check("beat 4.5 / interval 1 不触发", !CneLegacyEvents.shouldDance(4.5, 1));
    check("0.25 精度（beat 0.5 / 0.25）", CneLegacyEvents.shouldDance(0.5, 0.25));
    check("offset 起作用（interval 2）", !CneLegacyEvents.shouldDance(4, 2, 1) && CneLegacyEvents.shouldDance(5, 2, 1));

    Sys.println("[stage basis]");
    var cneStage = new StageData();
    Reflect.setField(cneStage, "cne", {positionBasis: "cne"});
    var charData = {position: [1030.0, 100.0]};
    var resolved = CneStageBinder.resolveCharacterPosition(cneStage, charData, 120, 340);
    check("cne basis 加 origin", resolved[0] == 1150 && resolved[1] == 440);

    var plainStage = new StageData();
    var plain = CneStageBinder.resolveCharacterPosition(plainStage, charData, 120, 340);
    check("vslice basis 原样", plain[0] == 1030 && plain[1] == 100);

    var rawStage = new StageData();
    Reflect.setField(rawStage, "cne", {positionBasis: "cne"});
    var rawChar = {position: [0.0, 0.0], cne: {rawPosition: [1030.0, 100.0]}};
    var rawResolved = CneStageBinder.resolveCharacterPosition(rawStage, rawChar, 120, 340);
    check("优先使用 cne.rawPosition", rawResolved[0] == 1150 && rawResolved[1] == 440);

    Sys.println(failures == 0 ? "ALL PASS" : failures + " FAILED");
    if (failures > 0) Sys.exit(1);
  }
}

class FakeContext implements CneEventContext
{
  public var cameraOnPlayer:Bool = false;
  public var bpm:Float = 0;
  public var timeSig:String = "";
  public var alt:Bool = false;
  public var swapped:String = "";
  public var unknown:String = "";
  public var hook:String = "";

  public function new() {}

  public function focusCamera(onPlayer:Bool):Void
    cameraOnPlayer = onPlayer;

  public function setBpm(value:Float):Void
    bpm = value;

  public function setTimeSignature(num:Int, den:Int):Void
    timeSig = num + "/" + den;

  public function setAltAnimation(enabled:Bool, charIndex:Int):Void
    alt = enabled;

  public function swapCharacter(target:String, characterId:String):Void
    swapped = target + ":" + characterId;

  public function danceProp(propName:String, beatInterval:Float):Void
    hook = propName;

  public function unknownEvent(name:String, values:Dynamic):Void
    unknown = name;

  public function songStart():Void
    hook = "songStart";

  public function stageDanceProps():Array<{name:String, interval:Float, offset:Int}>
    return [];

  public function noteHook(name:String, strumTime:Null<Float>):Void
    hook = name;
}