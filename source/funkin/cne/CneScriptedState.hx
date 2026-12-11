package funkin.cne;

import flixel.FlxG;
import flixel.FlxState;
import flixel.FlxSprite;
import flixel.math.FlxPoint;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import funkin.Conductor;
import funkin.Paths;
import funkin.ui.MusicBeatState;
import hscript.Expr;
import hscript.Interp;
import hscript.Parser;
import openfl.utils.AssetType;
import openfl.utils.Assets;

/**
 * 承载 CNE 脚本状态（`data/states/<名字>.hx`）的 MusicBeatState。
 *
 * 只暴露菜单脚本真正用得到的东西：往自己身上 add/remove 对象、FlxG、
 * 文本/精灵/补间、Conductor，以及五个回调。仍然是 V-Slice 的 state 生命周期，
 * 脚本只是寄生在上面。
 */
class CneScriptedState extends MusicBeatState
{
  public var scriptName(default, null):String;
  public var failed(default, null):Bool = false;

  var interp:Interp;
  var entry:Expr;

  var hasCreate:Bool = false;
  var hasUpdate:Bool = false;
  var hasStep:Bool = false;
  var hasBeat:Bool = false;
  var hasDestroy:Bool = false;

  public function new(name:String)
  {
    super();
    scriptName = name;
  }

  override function create():Void
  {
    super.create();

    if (!loadScript()) return;

    if (hasCreate) call('onCreate', []);
  }

  function loadScript():Bool
  {
    // 先找 .hx，再找 .hxc（Polymod 的脚本类格式）。
    var path:Null<String> = null;
    for (ext in ['.hx', '.hxc'])
    {
      var candidate:String = Paths.file('data/states/' + scriptName + ext, AssetType.TEXT);
      if (Assets.exists(candidate, AssetType.TEXT))
      {
        path = candidate;
        break;
      }
    }

    if (path == null)
    {
      trace('WARN: CNE 状态脚本不存在: $scriptName.hx/.hxc');
      failed = true;
      return false;
    }

    var source:Null<String> = Assets.getText(path);
    if (source == null || source.length == 0)
    {
      failed = true;
      return false;
    }

    try
    {
      var parser:Parser = new Parser();
      parser.allowJSON = true;
      parser.allowTypes = true;
      parser.allowMetadata = true;

      entry = parser.parseString(source);
      interp = new Interp();

      interp.variables.set('Std', Std);
      interp.variables.set('Math', Math);
      interp.variables.set('StringTools', StringTools);
      interp.variables.set('Reflect', Reflect);
      interp.variables.set('Json', haxe.Json);
      interp.variables.set('Type', Type);
      interp.variables.set('Date', Date);

      interp.variables.set('FlxG', FlxG);
      interp.variables.set('FlxSprite', FlxSprite);
      interp.variables.set('FlxText', FlxText);
      interp.variables.set('FlxTween', FlxTween);
      interp.variables.set('FlxEase', FlxEase);
      interp.variables.set('FlxColor', FlxColor);
      interp.variables.set('FlxPoint', FlxPoint);
      interp.variables.set('FlxTimer', FlxTimer);

      interp.variables.set('Conductor', Conductor);
      interp.variables.set('state', this);

      // 菜单脚本最核心的两个能力：往 state 上加东西、从 state 上摘东西。
      interp.variables.set('add', function(obj:Dynamic):Dynamic {
        add(cast obj);
        return obj;
      });
      interp.variables.set('remove', function(obj:Dynamic, splice:Bool = false):Dynamic {
        remove(cast obj, splice);
        return obj;
      });
      interp.variables.set('switchState', function(next:Dynamic):Void {
        if (next is FlxState) FlxG.switchState(() -> cast next);
      });

      interp.variables.set('curStep', 0);
      interp.variables.set('curBeat', 0);
      interp.variables.set('elapsed', 0.0);

      interp.execute(entry);

      hasCreate = interp.variables.get('onCreate') != null;
      hasUpdate = interp.variables.get('onUpdate') != null;
      hasStep = interp.variables.get('onStepHit') != null;
      hasBeat = interp.variables.get('onBeatHit') != null;
      hasDestroy = interp.variables.get('onDestroy') != null;

      if (!hasCreate && !hasUpdate && !hasStep && !hasBeat && !hasDestroy)
      {
        trace('WARN: CNE 状态脚本没有任何回调，已跳过: $scriptName');
        failed = true;
        return false;
      }

      trace('[CNE] 状态脚本已加载: $scriptName.hx');
      return true;
    }
    catch (e:Dynamic)
    {
      trace('WARN: CNE 状态脚本编译失败 ($scriptName): $e');
      failed = true;
      return false;
    }
  }

  function refreshClock():Void
  {
    var conductor:Null<Conductor> = Conductor.instance;
    if (conductor == null) return;
    interp.variables.set('curStep', conductor.currentStep);
    interp.variables.set('curBeat', conductor.currentBeat);
  }

  function call(name:String, args:Array<Dynamic>):Void
  {
    if (failed || interp == null) return;

    var fn:Dynamic = interp.variables.get(name);
    if (fn == null) return;

    try
    {
      Reflect.callMethod(null, fn, args);
    }
    catch (e:Dynamic)
    {
      trace('WARN: CNE 状态脚本 ${name}() 出错 ($scriptName): $e');
      failed = true;
    }
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (failed || !hasUpdate) return;
    refreshClock();
    interp.variables.set('elapsed', elapsed);
    call('onUpdate', [elapsed]);
  }

  override function stepHit():Bool
  {
    var ok:Bool = super.stepHit();
    if (failed || !hasStep) return ok;
    refreshClock();
    call('onStepHit', [Conductor.instance.currentStep]);
    return ok;
  }

  override function beatHit():Bool
  {
    var ok:Bool = super.beatHit();
    if (failed || !hasBeat) return ok;
    refreshClock();
    call('onBeatHit', [Conductor.instance.currentBeat]);
    return ok;
  }

  override function destroy():Void
  {
    if (!failed && hasDestroy) call('onDestroy', []);
    failed = true;
    super.destroy();
  }
}