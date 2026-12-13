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
 * 为什么需要它：`FlxState.create()` 是同步执行的，里面一旦崩掉，这一帧根本没画过，
 * 屏幕上只会是「上一帧」甚至黑的 —— 之前的 CneDebug / CneBootState 全卡在这个盲区里。
 *
 * 这里改成每帧（postUpdate）都检查当前 state 有没有诊断文字，没有就补上一个，
 * 并且文字挂在自己的相机上，不随游戏相机缩放/位移。于是：
 *   - 从主菜单开始屏幕上就一直有最后 9 条日志；
 *   - 进歌过程中真的崩了，屏幕会停在崩溃前的最后一帧，最后几行日志看得见。
 * 排查结束把 enabled 置 false 即可。
 */
class CneOverlay
{
	public static var enabled:Bool = true;
	public static var lines:Array<String> = [];

	static var installed:Bool = false;
	static var txt:FlxText = null;
	static var cam:FlxCamera = null;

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
		while (lines.length > 9) lines.shift();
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

		if (cam == null || FlxG.cameras.list.indexOf(cam) < 0)
		{
			cam = new FlxCamera(0, 0, FlxG.width, FlxG.height, 1);
			cam.bgColor.alpha = 0;
			cam.scroll.set(0, 0);
			FlxG.cameras.add(cam, false);
			txt = null;
		}

		if (txt == null)
		{
			txt = new FlxText(2, 2, FlxG.width - 4, lines.join('\n'), 9);
			txt.color = FlxColor.YELLOW;
			txt.borderStyle = FlxTextBorderStyle.OUTLINE;
			txt.borderSize = 1;
			txt.borderColor = FlxColor.BLACK;
			txt.wordWrap = true;
			txt.scrollFactor.set(0, 0);
			txt.cameras = [cam];
			state.add(txt);
		}
	}
}

#end
