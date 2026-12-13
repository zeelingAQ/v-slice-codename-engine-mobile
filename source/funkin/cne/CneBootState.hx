package funkin.cne;

#if CNE_GAME

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxState;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextBorderStyle;
import flixel.util.FlxColor;

/**
 * CNE 启动链的分帧执行器（黑屏排查用）。
 *
 * 每一步都「先画到屏幕上、下一帧才真正执行」，所以即使某一步把主线程卡死，
 * 屏幕上也会停在那一句，能直接看出卡在 bootstrap / buildChart / new PlayState 哪一段。
 *
 * 另外这里会把**上一轮**日志的尾部（CneLog.tail）画在最上面：
 * 如果上一轮是在 PlayState.create() 里卡死的（那种情况屏幕会一直停在最后一帧、看不到任何诊断字），
 * 重启一次应用就能在这里读到「上次走到哪一步」。
 *
 * 注意：屏幕上所有文字必须是纯 ASCII —— 引擎默认字体没有中文字形，中文会渲染成空白。
 */
class CneBootState extends FlxState
{
	var label:FlxText;
	var prevText:FlxText;
	var hold:Int = 200;
	var phase:Int = 0;
	var armed:Bool = false;
	var finished:Bool = false;

	override public function create():Void
	{
		super.create();

		CneDebug.reset();

		var prev = CneLog.tail(18);

		var bg = new FlxSprite(0, 0).makeGraphic(Std.int(FlxG.width), Std.int(FlxG.height), FlxColor.BLACK);
		bg.scrollFactor.set(0, 0);
		add(bg);

		label = new FlxText(8, 8, FlxG.width - 16, "", 12);
		label.color = FlxColor.YELLOW;
		label.wordWrap = true;
		label.borderStyle = FlxTextBorderStyle.OUTLINE;
		label.borderSize = 2;
		label.borderColor = FlxColor.BLACK;
		label.scrollFactor.set(0, 0);
		add(label);

		// 上一轮的日志单独一块，固定在屏幕上方，不会被 phase 文本冲掉
		prevText = new FlxText(8, 8, FlxG.width - 16, "", 11);
		prevText.color = FlxColor.CYAN;
		prevText.wordWrap = true;
		prevText.borderStyle = FlxTextBorderStyle.OUTLINE;
		prevText.borderSize = 1.5;
		prevText.borderColor = FlxColor.BLACK;
		prevText.scrollFactor.set(0, 0);
		prevText.text = '=== LAST RUN (previous launch) ===\n' + prev;
		add(prevText);

		label.y = FlxG.height * 0.45;
		label.text = 'CNE probe  phase 0/' + CneEntry.PHASES + '  ' + CneEntry.phaseName(0);

		CneLog.startRun();
		CneLog.write('boot: CneBootState created, prev tail shown above');
	}

	override public function update(elapsed:Float):Void
	{
		super.update(elapsed);
		if (finished) return;

		// 先把上轮日志留在屏幕上 ~3.5 秒，方便截图（否则第一帧就会被 phase 文本覆盖）
		if (hold > 0)
		{
			hold--;
			label.text = 'CNE probe: starting phases in ' + Std.string(Std.int(hold / 60.0)) + 's ...';
			return;
		}

		if (!armed)
		{
			// 先把当前 phase 画出来，下一帧再执行
			label.text = 'CNE probe  phase ' + phase + '/' + CneEntry.PHASES + '  ' + CneEntry.phaseName(phase) + '\n\nsteps:\n' + CneDebug.dump();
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
			label.text = 'CNE probe: switching to PlayState now\n' + 'if the screen stays black, RESTART THE APP\n' + 'and the next boot screen will show where it stopped.';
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
