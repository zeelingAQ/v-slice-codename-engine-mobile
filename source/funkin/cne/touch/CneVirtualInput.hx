package funkin.cne.touch;

#if CNE_TOUCH
import flixel.input.FlxInput.FlxInputState;
import flixel.input.actions.FlxAction;
import flixel.input.actions.FlxActionInput.FlxInputDevice;
import flixel.input.actions.FlxActionInputDigital;
import funkin.PlayerSettings;
import funkin.input.Controls;

/**
 * 把 `CneTouchPad` 的按键状态伪装成一条 flixel 输入，挂进现有的 FunkinAction。
 *
 * 这样 `controls.NOTE_LEFT_P` / `NOTE_LEFT` / `UI_LEFT` 这些原有的读取点
 * 全部自动生效，不用改 V-Slice 的输入层，也不用开官方触屏开关。
 */
@:access(funkin.input.Controls)
class CneVirtualInput extends FlxActionInputDigital
{
  var keyIds:Array<Int>;

  static var registered:Bool = false;

  public function new(keyIds:Array<Int>, trigger:FlxInputState)
  {
    super(FlxInputDevice.OTHER, 0, trigger);
    this.keyIds = keyIds;
  }

  override public function check(action:FlxAction):Bool
  {
    return switch (trigger)
    {
      case PRESSED:
        anyDown();
      case JUST_PRESSED:
        anyJustPressed();
      case RELEASED:
        !anyDown();
      case JUST_RELEASED:
        anyJustReleased();
      default:
        false;
    }
  }

  function anyDown():Bool
  {
    for (id in keyIds)
      if (CneTouchPad.isDown(id)) return true;
    return false;
  }

  function anyJustPressed():Bool
  {
    for (id in keyIds)
      if (CneTouchPad.isJustPressed(id)) return true;
    return false;
  }

  function anyJustReleased():Bool
  {
    for (id in keyIds)
      if (CneTouchPad.isJustReleased(id)) return true;
    return false;
  }

  /** 给主/副玩家的 Controls 各挂一遍虚拟输入（只挂一次）。 */
  public static function registerAll():Void
  {
    if (registered) return;
    registered = true;

    bindPlayer(PlayerSettings.player1);
    bindPlayer(PlayerSettings.player2);
  }

  static function bindPlayer(settings:Null<PlayerSettings>):Void
  {
    if (settings == null) return;
    var controls = settings.controls;
    if (controls == null) return;

    // 音符键：右手四键 或 左手方向区都能打
    bind(controls, 'note_left', [CneTouchPad.KEY_NOTE_LEFT, CneTouchPad.KEY_DPAD_LEFT]);
    bind(controls, 'note_down', [CneTouchPad.KEY_NOTE_DOWN, CneTouchPad.KEY_DPAD_DOWN]);
    bind(controls, 'note_up', [CneTouchPad.KEY_NOTE_UP, CneTouchPad.KEY_DPAD_UP]);
    bind(controls, 'note_right', [CneTouchPad.KEY_NOTE_RIGHT, CneTouchPad.KEY_DPAD_RIGHT]);

    // 菜单/取消等界面操作只认左手方向区，避免右手打谱时误触菜单
    bind(controls, 'ui_left', [CneTouchPad.KEY_DPAD_LEFT]);
    bind(controls, 'ui_down', [CneTouchPad.KEY_DPAD_DOWN]);
    bind(controls, 'ui_up', [CneTouchPad.KEY_DPAD_UP]);
    bind(controls, 'ui_right', [CneTouchPad.KEY_DPAD_RIGHT]);
  }

  static function bind(controls:Controls, actionName:String, keyIds:Array<Int>):Void
  {
    var action = controls.byName.get(actionName);
    if (action == null)
    {
      trace('[CNE_TOUCH] 找不到 action: $actionName');
      return;
    }

    action.add(new CneVirtualInput(keyIds, PRESSED));
    action.add(new CneVirtualInput(keyIds, JUST_PRESSED));
    action.add(new CneVirtualInput(keyIds, JUST_RELEASED));
  }
}

#end