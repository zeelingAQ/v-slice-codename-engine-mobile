package funkin.cne;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.math.FlxPoint;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import funkin.Conductor;
import funkin.Paths;
import funkin.play.PlayState;
import funkin.play.character.BaseCharacter;
import funkin.play.stage.Stage;
import hscript.Expr;
import hscript.Interp;
import hscript.Parser;
import openfl.utils.AssetType;
import openfl.utils.Assets;

/**
 * 极简的 CNE 舞台脚本宿主（副系统）。
 *
 * 只做一件事：把 `data/cne/stages/<舞台id>.hx` 当成 CNE 风格脚本跑起来，
 * 提供 onCreate / onUpdate / onStepHit / onBeatHit / onDestroy 五个回调，
 * 以及脚本最常用的全局符号。运行时仍然是 V-Slice 的，这里只是旁路执行。
 *
 * 与 CNE 的差异：
 * - 没有 Fox 3D、ModState、GameOverSubstate 那一整套类；
 * - `game` 就是 V-Slice 的 PlayState 实例，字段名不完全等同 CNE，
 *   脚本里写了引擎没有的字段会抛错，宿主捕获后打印一次并停用该脚本，不会崩游戏；
 * - `dad` / `boyfriend` / `girlfriend` 是 CneCharProxy 包装，提供 playAnim 等兼容方法。
 */
class CneScriptHost
{
  /**
   * 全局开关：为 false 时任何舞台脚本都不加载，整套脚本层等于不存在。
   */
  public static var enabled:Bool = true;

  public var stageId(default, null):String;
  public var failed(default, null):Bool = false;

  var interp:Interp;
  var entry:Expr;
  var stage:Stage;
  var created:Bool = false;

  // 载入时就把"脚本到底实现了哪几个回调"记下来，没实现的一律不进入每帧路径。
  var hasCreate:Bool = false;
  var hasUpdate:Bool = false;
  var hasStep:Bool = false;
  var hasBeat:Bool = false;
  var hasDestroy:Bool = false;

  public function new(stage:Stage, stageId:String)
  {
    this.stage = stage;
    this.stageId = stageId;
  }

  /**
   * 舞台 id 对应 `data/cne/stages/<id>.hx` 时创建宿主，否则返回 null。
   */
  public static function create(stage:Stage, stageId:String):Null<CneScriptHost>
  {
    if (!enabled || !funkin.Preferences.cneCompat) return null;
    if (stageId == null || stageId.length == 0) return null;

    var path:String = Paths.file('data/cne/stages/' + stageId + '.hx', AssetType.TEXT);
    if (!Assets.exists(path, AssetType.TEXT)) return null;

    var source:String = Assets.getText(path);
    if (source == null || source.length == 0) return null;

    var host:CneScriptHost = new CneScriptHost(stage, stageId);
    if (!host.load(source)) return null;

    trace('[CNE] 舞台脚本已加载: $stageId.hx');
    return host;
  }

  function load(source:String):Bool
  {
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
      interp.variables.set('FlxTween', FlxTween);
      interp.variables.set('FlxEase', FlxEase);
      interp.variables.set('FlxColor', FlxColor);
      interp.variables.set('FlxPoint', FlxPoint);
      interp.variables.set('FlxTimer', FlxTimer);

      interp.variables.set('Conductor', Conductor);
      interp.variables.set('PlayState', PlayState);
      interp.variables.set('stage', stage);

      interp.variables.set('curStep', 0);
      interp.variables.set('curBeat', 0);
      interp.variables.set('elapsed', 0.0);

      interp.execute(entry);

      hasCreate = interp.variables.get('onCreate') != null;
      hasUpdate = interp.variables.get('onUpdate') != null;
      hasStep = interp.variables.get('onStepHit') != null;
      hasBeat = interp.variables.get('onBeatHit') != null;
      hasDestroy = interp.variables.get('onDestroy') != null;

      // 一个回调都没实现，等于空脚本，直接不挂宿主。
      if (!hasCreate && !hasUpdate && !hasStep && !hasBeat && !hasDestroy)
      {
        trace('WARN: CNE 舞台脚本没有任何回调，已跳过: $stageId');
        return false;
      }

      return true;
    }
    catch (e:Dynamic)
    {
      trace('WARN: CNE 舞台脚本编译失败 ($stageId): $e');
      failed = true;
      return false;
    }
  }

  /**
   * 每次回调前刷新一次绑定，保证角色是这一帧的真实对象。
   */
  function refreshBindings():Void
  {
    var playState:Null<PlayState> = PlayState.instance;
    interp.variables.set('game', playState);

    var conductor:Null<Conductor> = Conductor.instance;
    if (conductor != null)
    {
      interp.variables.set('curStep', conductor.currentStep);
      interp.variables.set('curBeat', conductor.currentBeat);
    }

    if (stage != null)
    {
      interp.variables.set('dad', charProxy(stage.getDad()));
      interp.variables.set('opponent', charProxy(stage.getOpponent()));
      interp.variables.set('boyfriend', charProxy(stage.getBoyfriend()));
      interp.variables.set('girlfriend', charProxy(stage.getGirlfriend()));
    }
  }

  static function charProxy(character:Null<BaseCharacter>):Null<CneCharProxy>
  {
    return character == null ? null : new CneCharProxy(character);
  }

  function call(name:String, args:Array<Dynamic>, required:Bool):Void
  {
    if (failed || interp == null) return;

    var fn:Dynamic = interp.variables.get(name);
    if (fn == null)
    {
      if (required) trace('WARN: CNE 脚本缺少 ${name}() ($stageId)');
      return;
    }

    try
    {
      Reflect.callMethod(null, fn, args);
    }
    catch (e:Dynamic)
    {
      trace('WARN: CNE 脚本 ${name}() 执行出错 ($stageId): $e');
      failed = true;
    }
  }

  public function onCreate():Void
  {
    if (!hasCreate) return;
    refreshBindings();
    call('onCreate', [], false);
    created = true;
  }

  /**
   * 每帧只有一个分支：脚本没写 onUpdate 就直接返回，不做任何解释器操作。
   */
  public function update(elapsed:Float):Void
  {
    if (failed) return;

    if (!created) onCreate();
    if (failed || !hasUpdate) return;

    refreshBindings();
    interp.variables.set('elapsed', elapsed);
    call('onUpdate', [elapsed], false);
  }

  public function stepHit(step:Int):Void
  {
    if (failed || !hasStep) return;
    refreshBindings();
    call('onStepHit', [step], false);
  }

  public function beatHit(beat:Int):Void
  {
    if (failed || !hasBeat) return;
    refreshBindings();
    call('onBeatHit', [beat], false);
  }

  public function destroy():Void
  {
    if (!hasDestroy)
    {
      failed = true;
      return;
    }
    call('onDestroy', [], false);
    failed = true;
  }
}

/**
 * CNE 的角色代理：把 CNE 脚本常用的方法名接到 V-Slice 的 BaseCharacter 上。
 */
class CneCharProxy
{
  public var character(default, null):BaseCharacter;

  public function new(character:BaseCharacter)
  {
    this.character = character;
  }

  public var x(get, set):Float;

  function get_x():Float return character.x;

  function set_x(v:Float):Float return character.x = v;

  public var y(get, set):Float;

  function get_y():Float return character.y;

  function set_y(v:Float):Float return character.y = v;

  public var alpha(get, set):Float;

  function get_alpha():Float return character.alpha;

  function set_alpha(v:Float):Float return character.alpha = v;

  public var angle(get, set):Float;

  function get_angle():Float return character.angle;

  function set_angle(v:Float):Float return character.angle = v;

  public var visible(get, set):Bool;

  function get_visible():Bool return character.visible;

  function set_visible(v:Bool):Bool return character.visible = v;

  public var flipX(get, set):Bool;

  function get_flipX():Bool return character.flipX;

  function set_flipX(v:Bool):Bool return character.flipX = v;

  /**
   * CNE: dad.playAnim("singLEFT", true) / dad.playAnim("idle")
   */
  public function playAnim(name:String, forced:Bool = false, reverse:Bool = false, startFrame:Int = 0):Void
  {
    character.playAnimation(name, forced, false, reverse);
  }

  public function dance():Void
  {
    character.dance();
  }

  /**
   * 兼容占位：CNE 脚本偶尔读 dad.getAnimName()，这里不做动画名追踪，返回空串。
   */
  public function getAnimName():String
  {
    return '';
  }
}