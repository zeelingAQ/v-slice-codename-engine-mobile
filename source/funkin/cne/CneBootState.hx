package funkin.cne;

#if CNE_GAME

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxState;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextBorderStyle;
import flixel.util.FlxColor;

/**
 * CNE 启动链的分帧执行器（黑屏 / 闪退排查用）。
 *
 * 设计原则（#45 / #50 教训）：`create()` 是同步执行的，里面一旦炸掉，屏幕一帧都没画过，
 * 表现出来就是「全黑 + 直接闪退，什么字都没有」。所以：
 *
 *   1. create() 只建背景和一行文字，不做任何文件 IO、不建线程；
 *   2. 每一个 phase 独占一帧，且「先画屏幕、下一帧再执行」；
 *   3. 屏幕上永远停着「上一句话」，卡死/闪退时那一句就是断点。
 *
 * #51：删掉全部文件 IO（第 2 帧的 CneLog.tail 读写文件在安卓上直接把进程带走）。
 * 现在日志只在内存 + 屏幕 overlay 里，屏幕是唯一观测通道。
 *
 * 屏幕上所有文字必须是纯 ASCII —— 引擎默认字体没有中文字形，中文会渲染成空白。
 */
class CneBootState extends FlxState
{
	static inline var HOLD_FRAMES:Int = 40;

	var bg:FlxSprite;
	var label:FlxText;

	var frame:Int = 0;
	var hold:Int = HOLD_FRAMES;
	var phase:Int = 0;
	var armed:Bool = false;
	var finished:Bool = false;

	override public function create():Void
	{
		super.create();

		bg = new FlxSprite(0, 0).makeGraphic(Std.int(FlxG.width), Std.int(FlxG.height), FlxColor.BLACK);
		bg.scrollFactor.set(0, 0);
		add(bg);

		// y 放到下半屏，给 CneOverlay 的 9px 黄字让位，两者不重叠
		label = new FlxText(8, FlxG.height * 0.55, FlxG.width - 16, '', 14);
		label.color = FlxColor.YELLOW;
		label.wordWrap = true;
		label.borderStyle = FlxTextBorderStyle.OUTLINE;
		label.borderSize = 2;
		label.borderColor = FlxColor.BLACK;
		label.scrollFactor.set(0, 0);
		add(label);

		label.text = 'CNE probe: state created  ' + FlxG.width + 'x' + FlxG.height;
	}

	override public function update(elapsed:Float):Void
	{
		super.update(elapsed);
		if (finished) return;
		frame++;

		// 第 1 帧：证明画面能画（此时还没有任何额外动作）
		if (frame == 1)
		{
			label.text = 'CNE probe: frame 1 ok (no file IO at all)';
			return;
		}

		// 第 2 帧：证明 update 连续跑起来了（上一版就是死在这一帧的文件读取上）
		if (frame == 2)
		{
			label.text = 'CNE probe: frame 2 ok, phases start in ' + Std.int(HOLD_FRAMES / 60.0) + 's';
			return;
		}

		if (hold > 0)
		{
			hold--;
			return;
		}

		if (!armed)
		{
			// 先把当前 phase 画出来，下一帧再执行
			label.text = 'CNE probe  phase ' + phase + '/' + CneEntry.PHASES + '  ' + CneEntry.phaseName(phase) + '\n\nsteps:\n'
				+ CneDebug.dump();
			armed = true;
			return;
		}

		armed = false;

		var t0 = haxe.Timer.stamp();
		var done = CneEntry.runPhase(phase);
		var cost = Std.int((haxe.Timer.stamp() - t0) * 1000);

		var err = CneEntry.lastError;
		if (err != null)
		{
			CneLog.write('boot: phase ' + phase + ' FAILED in ' + cost + 'ms: ' + err);
			label.text = 'CNE probe FAILED @ phase ' + phase + ' (' + cost + 'ms)\n' + CneEntry.phaseName(phase) + '\n\n' + err;
			finished = true;
			return;
		}

		if (done)
		{
			CneLog.write('boot: all phases done (' + cost + 'ms), switching to PlayState');
			label.text = 'CNE probe: switching to PlayState now (' + cost + 'ms)\n' + 'if the screen stays black, the last line on top-left is where it stopped.';
			finished = true;
			CneEntry.switchToPending();
			return;
		}

		CneLog.write('boot: phase ' + phase + ' done in ' + cost + 'ms');
		phase++;
		label.text = 'phase ' + (phase - 1) + ' done in ' + cost + 'ms\n\nsteps:\n' + CneDebug.dump();
	}
}

#end
