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
	static inline var HOLD_FRAMES:Int = 240;

	var bg:FlxSprite;
	var label:FlxText;
	var prevText:FlxText;
	var statText:FlxText;
	var prevCache:String = '';
	var rawCache:String = '(not read)';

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
		label = new FlxText(8, FlxG.height * 0.66, FlxG.width - 16, '', 13);
		label.color = FlxColor.YELLOW;
		label.wordWrap = true;
		label.borderStyle = FlxTextBorderStyle.OUTLINE;
		label.borderSize = 2;
		label.borderColor = FlxColor.BLACK;
		label.scrollFactor.set(0, 0);
		add(label);

		statText = new FlxText(10, FlxG.height * 0.62, FlxG.width - 20, '', 9);
		statText.color = FlxColor.ORANGE;
		statText.borderStyle = FlxTextBorderStyle.OUTLINE;
		statText.borderSize = 1.5;
		statText.borderColor = FlxColor.BLACK;
		statText.scrollFactor.set(0, 0);
		add(statText);

		label.text = 'CNE probe: state created  ' + FlxG.width + 'x' + FlxG.height;
	}

	override public function update(elapsed:Float):Void
	{
		super.update(elapsed);

		// 关键：每帧都先把「上一轮 + 本轮」刷到屏幕上，这样即使下一帧被 PlayState 卡死，
		// 冻结的那一帧里也已经带着最新的 THIS RUN
		if (prevText != null)
		{
			try
			{
				prevText.text = '=== LAST RUN (previous process) ===\n' + prevCache
					+ '\n=== THIS RUN (n=' + CneLog.count + ') ===\n' + CneLog.tail(16)
					+ '\n=== RAW SAVED TAIL (n=10) ===\n' + rawCache;
			}
			catch (e:Dynamic) {}
		}
		if (statText != null)
		{
			try
			{
				statText.text = 'boot ' + frame + '  hold ' + hold + '  phase ' + phase + '  ' + CneLog.statusText();
			}
			catch (e:Dynamic) {}
		}

		if (finished) return;
		frame++;

		// 第 1 帧：证明画面能画（此时还没有任何额外动作）
		if (frame == 1)
		{
			label.text = 'CNE probe: frame 1 ok (no file IO at all)';
			return;
		}

		// 第 2 帧：只负责「把下一句画出来」，真正的读取放在第 3 帧
		// 这样万一读取把进程带走，屏幕上停着的是这一句，能确定凶手是它
		if (frame == 2)
		{
			label.text = 'CNE probe: frame 2, reading LAST RUN (SharedObject) next frame ...';
			return;
		}

		// 第 3 帧：读上一轮（上一次进程）留下的最后几步，显示出来
		if (frame == 3)
		{
			var prev = '(read failed)';
			try
			{
				prev = CneLog.previousRun(26);
			}
			catch (e:Dynamic)
			{
				prev = '(previous THROW ' + Std.string(e) + ')';
			}

			prevText = new FlxText(10, 8, FlxG.width - 20, '', 10);
			prevText.color = FlxColor.CYAN;
			prevText.wordWrap = true;
			prevText.borderStyle = FlxTextBorderStyle.OUTLINE;
			prevText.borderSize = 1.5;
			prevText.borderColor = FlxColor.BLACK;
			prevText.scrollFactor.set(0, 0);
			rawCache = '(read failed)';
			try
			{
				rawCache = CneLog.savedTail(10);
			}
			catch (e:Dynamic)
			{
				rawCache = '(raw THROW ' + Std.string(e) + ')';
			}

			prevCache = prev;
			prevText.text = '=== LAST RUN (previous process) ===\n' + prev
				+ '\n=== RAW SAVED TAIL ===\n' + rawCache;
			add(prevText);

			label.text = 'CNE probe: frame 3 ok (previous-run read done), hold ' + Std.int(HOLD_FRAMES / 60.0) + 's';
			return;
		}

		// 第 4 帧：清空上一轮记录，开始记这一轮
		if (frame == 4)
		{
			label.text = 'CNE probe: frame 4, clearing saved log ...';
			return;
		}

		if (frame == 5)
		{
			CneLog.write(CneLog.MARKER);
			CneLog.write('boot: run start');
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
			CneLog.write('boot: all phases done (' + cost + 'ms), calling switchToPending');
			label.text = 'CNE probe: switching to PlayState now\n' + 'PlayState.create runs synchronously here.\nRESTART the app and the next boot screen will show the last step it reached.';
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
