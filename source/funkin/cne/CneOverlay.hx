package funkin.cne;

#if CNE_GAME

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxState;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextBorderStyle;
import flixel.util.FlxColor;

/**
 * 全程在线的诊断日志（黑屏/闪退排查用）。
 *
 * 教训（#50 装机实测）：之前给 overlay 建了独立 FlxCamera，
 * 但 flixel 的相机是按 flashSprite 子节点顺序合成的 —— `FlxG.cameras.add(cam, false)`
 * 加进去的相机排在已有相机「后面」，会被主相机的全屏背景直接盖掉，
 * 屏幕上永远一个字都看不到（#44/#45/#48/#49 的「啥也没有」有一半是这个原因）。
 *
 * 现在不建相机：文本直接挂到当前 state，用默认相机（FlxG.camera），
 * 靠「后 add 的成员在上层」来保证可见。字号放大到 16，保证 2400x1080 下看得清。
 */
class CneOverlay
{
	public static var enabled:Bool = true;
	public static var lines:Array<String> = [];

	static var installed:Bool = false;
	static var txt:FlxText = null;
	static var owner:FlxState = null;

	public static function install():Void
	{
		if (!enabled || installed) return;
		installed = true;
		FlxG.signals.postUpdate.add(onFrame);
		add('overlay installed');
	}

	public static function add(s:String):Void
	{
		lines.push(s);
		while (lines.length > 8) lines.shift();
		if (txt != null) refresh();
	}

	static function refresh():Void
	{
		if (txt == null) return;
		txt.text = lines.join('\n');
	}

	static function onFrame():Void
	{
		if (!enabled) return;
		var state:FlxState = FlxG.state;
		if (state == null) return;

		// state 换了就重建（旧文本已经随旧 state 一起销毁）
		if (owner != state)
		{
			owner = state;
			txt = null;
		}

		if (txt == null)
		{
			txt = new FlxText(4, 4, FlxG.width - 8, lines.join('\n'), 16);
			txt.color = FlxColor.YELLOW;
			txt.borderStyle = FlxTextBorderStyle.OUTLINE;
			txt.borderSize = 2;
			txt.borderColor = FlxColor.BLACK;
			txt.wordWrap = true;
			txt.scrollFactor.set(0, 0);
			txt.cameras = [FlxG.camera];
			state.add(txt);
		}
	}
}

#end
