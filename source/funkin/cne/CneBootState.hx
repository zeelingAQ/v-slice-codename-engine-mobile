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
 * 设计原则（#45 教训）：`create()` 是同步执行的，里面一旦炸掉，屏幕一帧都没画过，
 * 表现出来就是「全黑 + 直接闪退，什么字都没有」。所以现在：
 *
 *   1. create() 只建背景和一行文字，不做任何文件 IO、不建线程；
 *   2. 读上一轮日志、打开新日志、跑每一个 phase，各自独占一帧；
 *   3. 每次危险动作之前画面都已经渲染过，卡死/闪退时屏幕上一定停着「上一句话」。
 *
 * 屏幕上所有文字必须是纯 ASCII —— 引擎默认字体没有中文字形，中文会渲染成空白。
 */
class CneBootState extends FlxState
{
	static inline var HOLD_FRAMES:Int = 180;

	var bg:FlxSprite;
	var label:FlxText;
	var prevText:FlxText;

	var frame:Int = 0;
	var hold:Int = HOLD_FRAMES;
	var phase:Int = 0;
	var armed:Bool = false;
	var finished:Bool = false;

	override public function create():Void
	{
		super.create();
		CneDebug.reset();

		bg = new FlxSprite(0, 0).makeGraphic(Std.int(FlxG.width), Std.int(FlxG.height), FlxColor.BLACK);
		bg.scrollFactor.set(0, 0);
		add(bg);

		label = new FlxText(8, 8, FlxG.width - 16, '', 12);
		label.color = FlxColor.YELLOW;
		label.wordWrap = true;
		label.borderStyle = FlxTextBorderStyle.OUTLINE;
		label.borderSize = 2;
		label.borderColor = FlxColor.BLACK;
		label.scrollFactor.set(0, 0);
		add(label);

		// 这一行在 create 里就写好：能看到它，说明 state 切换和渲染都是好的
		label.text = 'CNE probe: state created  ' + FlxG.width + 'x' + FlxG.height;
	}

	override public function update(elapsed:Float):Void
	{
		super.update(elapsed);
		if (finished) return;
		frame++;

		// 第 1 帧：证明画面能画（此时还没有任何 IO）
		if (frame == 1)
		{
			label.text = 'CNE probe: frame 1 ok, reading last log next';
			return;
		}

		// 第 2 帧：单独读上一轮日志
		if (frame == 2)
		{
			var prev = '(skipped)';
			try
			{
				prev = CneLog.tail(18);
			}
			catch (e:Dynamic)
			{
				prev = '(tail THROW ' + Std.string(e) + ')';
			}

			prevText = new FlxText(8, 8, FlxG.width - 16, '', 11);
			prevText.color = FlxColor.CYAN;
			prevText.wordWrap = true;
			prevText.borderStyle = FlxTextBorderStyle.OUTLINE;
			prevText.borderSize = 1.5;
			prevText.borderColor = FlxColor.BLACK;
			prevText.scrollFactor.set(0, 0);
			prevText.text = '=== LAST RUN (previous launch) ===\n' + prev;
			add(prevText);

			label.y = FlxG.height * 0.5;
			label.text = 'log path:\n' + CneLog.pathText() + '\n\nopening log file next frame...';
			return;
		}

		// 第 3 帧：单独打开新日志
		if (frame == 3)
		{
			var msg = 'log opened';
			try
			{
				CneLog.startRun();
			}
			catch (e:Dynamic)
			{
				msg = 'startRun THROW ' + Std.string(e);
			}
			CneLog.write('boot: frame 3, ' + msg);
			label.text = 'CNE probe ready (' + msg + ')\nphases start in ' + Std.int(HOLD_FRAMES / 60.0) + 's ...';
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
			label.text = 'CNE probe: switching to PlayState now (' + cost + 'ms)\n' + 'if the screen stays black, RESTART THE APP\n'
				+ 'and the next boot screen will show where it stopped.';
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
