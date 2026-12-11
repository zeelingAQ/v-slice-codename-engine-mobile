package funkin.cne.touch;

#if CNE_TOUCH
import flixel.FlxG;
import flixel.FlxState;
import flixel.group.FlxGroup;
import flixel.util.FlxColor;

/**
 * CNE 风格的虚拟按键面板（默认 RIGHT_FULL 布局：左手方向区、右手音符区）。
 *
 * 不启用 Funkin 官方的 FEATURE_TOUCH_CONTROLS，也不使用它的 hitbox 分区方案；
 * 这里自己画按钮、自己分发触摸，按下的状态通过 `CneVirtualInput` 注入到
 * 现有的 `Controls`（FunkinAction）里，所以打谱、角色唱歌、菜单都走同一套输入。
 *
 * 开关：编译期 `-DCNE_TOUCH`。
 */
class CneTouchPad extends FlxGroup
{
  // 音符键（右手区）
  public static inline var KEY_NOTE_LEFT:Int = 0;
  public static inline var KEY_NOTE_DOWN:Int = 1;
  public static inline var KEY_NOTE_UP:Int = 2;
  public static inline var KEY_NOTE_RIGHT:Int = 3;

  // 方向键（左手区）
  public static inline var KEY_DPAD_LEFT:Int = 4;
  public static inline var KEY_DPAD_DOWN:Int = 5;
  public static inline var KEY_DPAD_UP:Int = 6;
  public static inline var KEY_DPAD_RIGHT:Int = 7;

  public static var instance:Null<CneTouchPad> = null;

  var buttons:Array<CneTouchButton> = [];

  public function new(size:Int = 0)
  {
    super();

    var unit:Int = size > 0 ? size : Std.int(Math.max(64, Math.min(112, Math.min(FlxG.width, FlxG.height) * 0.115)));
    var gap:Int = Std.int(unit * 0.12);
    var margin:Int = Std.int(unit * 0.35);

    // 右手：音符键 2x2（左上=左键，右下=右键，构成菱形手感）
    addButton(FlxG.width - margin - unit * 2 - gap, FlxG.height - margin - unit, unit, KEY_NOTE_LEFT, '<',
      FlxColor.fromRGB(200, 60, 220));
    addButton(FlxG.width - margin - unit, FlxG.height - margin - unit, unit, KEY_NOTE_DOWN, 'v',
      FlxColor.fromRGB(60, 140, 240));
    addButton(FlxG.width - margin - unit * 2 - gap, FlxG.height - margin - unit * 2 - gap, unit, KEY_NOTE_UP, '^',
      FlxColor.fromRGB(70, 200, 110));
    addButton(FlxG.width - margin - unit, FlxG.height - margin - unit * 2 - gap, unit, KEY_NOTE_RIGHT, '>',
      FlxColor.fromRGB(230, 70, 70));

    // 左手：方向区 2x2
    addButton(margin, FlxG.height - margin - unit, unit, KEY_DPAD_LEFT, '<', FlxColor.fromRGB(150, 150, 150));
    addButton(margin + unit + gap, FlxG.height - margin - unit, unit, KEY_DPAD_DOWN, 'v', FlxColor.fromRGB(150, 150, 150));
    addButton(margin, FlxG.height - margin - unit * 2 - gap, unit, KEY_DPAD_UP, '^', FlxColor.fromRGB(150, 150, 150));
    addButton(margin + unit + gap, FlxG.height - margin - unit * 2 - gap, unit, KEY_DPAD_RIGHT, '>', FlxColor.fromRGB(150, 150, 150));

    instance = this;
  }

  function addButton(x:Float, y:Float, size:Int, keyId:Int, glyph:String, color:FlxColor):Void
  {
    var button = new CneTouchButton(x, y, size, keyId, glyph, color);
    add(button);
    add(button.glyph);
    buttons.push(button);
  }

  override public function update(elapsed:Float):Void
  {
    super.update(elapsed);

    dispatchTouches();

    for (button in buttons)
    {
      button.tick();
      button.refreshVisual();
    }
  }

  /** 每帧先把所有键置为松开，再按触摸点重新按下（支持同时多指）。 */
  function dispatchTouches():Void
  {
    for (button in buttons)
      button.setDown(false);

    for (touch in FlxG.touches.list)
    {
      if (!touch.pressed) continue;

      for (button in buttons)
      {
        if (button.hit(touch.x, touch.y))
        {
          button.setDown(true);
          break;
        }
      }
    }
  }

  public function buttonFor(keyId:Int):Null<CneTouchButton>
  {
    for (button in buttons)
      if (button.keyId == keyId) return button;
    return null;
  }

  // --- 静态查询（给 CneVirtualInput 用） ---

  public static function isDown(keyId:Int):Bool
  {
    var pad = instance;
    if (pad == null) return false;
    var button = pad.buttonFor(keyId);
    return button != null && button.isDown;
  }

  public static function isJustPressed(keyId:Int):Bool
  {
    var pad = instance;
    if (pad == null) return false;
    var button = pad.buttonFor(keyId);
    return button != null && button.isDown && button.framesDown == 1;
  }

  public static function isJustReleased(keyId:Int):Bool
  {
    var pad = instance;
    if (pad == null) return false;
    var button = pad.buttonFor(keyId);
    return button != null && !button.isDown && button.framesUp == 1;
  }

  /**
   * 挂到 PlayState 上：建面板 + 把虚拟输入注册进主副玩家的 Controls。
   */
  public static function install(state:FlxState):Void
  {
    // 双系统：V-Slice 模式下 CNE 层整体不参与，虚拟按键也不装。
    if (!funkin.Preferences.cneCompat) return;
    if (instance != null) return;
    if (state == null) return;

    state.add(new CneTouchPad());
    CneVirtualInput.registerAll();
  }

  override public function destroy():Void
  {
    if (instance == this) instance = null;
    buttons = null;
    super.destroy();
  }
}

#end