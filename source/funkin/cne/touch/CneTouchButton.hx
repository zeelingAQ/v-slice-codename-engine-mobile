package funkin.cne.touch;

#if CNE_TOUCH
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextBorderStyle;
import flixel.util.FlxColor;

/**
 * 一枚虚拟按键。
 *
 * 只有状态机，不处理触摸：触摸命中由 `CneTouchPad` 每帧统一分发，
 * 这样多点触控（同时按 4 个键）不会互相抢。
 */
class CneTouchButton extends FlxSprite
{
  /** 按键编号，见 `CneTouchPad.KEY_*`。 */
  public var keyId:Int;

  public var glyph:FlxText;

  public var isDown(default, null):Bool = false;

  /** 按住已经持续了几帧；1 表示这一帧刚按下。 */
  public var framesDown(default, null):Int = 0;

  /** 松手后已经过了几帧；1 表示这一帧刚松开。 */
  public var framesUp(default, null):Int = 0;

  var size:Int;

  public function new(x:Float, y:Float, size:Int, keyId:Int, glyphText:String, color:FlxColor)
  {
    super(x, y);

    this.keyId = keyId;
    this.size = size;

    makeGraphic(size, size, color);
    alpha = 0.38;

    glyph = new FlxText(0, 0, size, glyphText, Std.int(size * 0.52));
    glyph.setFormat(null, Std.int(size * 0.52), FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    glyph.y = (size - glyph.height) * 0.5;
    glyph.borderSize = 1.5;
    glyph.scrollFactor.set(0, 0);
    scrollFactor.set(0, 0);
  }

  /** 由触摸分发器调用：本帧是否被按住。 */
  public function setDown(value:Bool):Void
  {
    if (value == isDown) return;

    isDown = value;
    if (value)
    {
      framesDown = 1;
      framesUp = 0;
    }
    else
    {
      framesUp = 1;
      framesDown = 0;
    }
  }

  /** 每帧推进计数器。 */
  public function tick():Void
  {
    if (isDown && framesDown > 0) framesDown++;
    if (!isDown && framesUp > 0) framesUp++;
  }

  public function hit(testX:Float, testY:Float):Bool
  {
    return testX >= x && testX <= x + size && testY >= y && testY <= y + size;
  }

  public function refreshVisual():Void
  {
    alpha = isDown ? 0.85 : 0.38;
    if (glyph != null) glyph.alpha = isDown ? 1 : 0.75;
  }
}

#end