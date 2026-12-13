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
 */
class CneBootState extends FlxState
{
	var label:FlxText;
	var phase:Int = 0;
	var armed:Bool = false;
	var finished:Bool = false;

	override public function create():Void
	{
		super.create();

		CneDebug.reset();

		var bg = new FlxSprite(0, 0).makeGraphic(Std.int(FlxG.width), Std.int(FlxG.height), FlxColor.BLACK);
		bg.scrollFactor.set(0, 0);
		add(bg);

		label = new FlxText(8, 8, FlxG.width - 16, "", 13);
		label.color = FlxColor.YELLOW;
		label.wordWrap = true;
		label.borderStyle = FlxTextBorderStyle.OUTLINE;
		label.borderSize = 2;
		label.borderColor = FlxColor.BLACK;
		label.scrollFactor.set(0, 0);
		add(label);

		label.text = 'CNE 启动中  phase 0/' + CneEntry.PHASES + '\n' + CneEntry.phaseName(0);
	}

	override public function update(elapsed:Float):Void
	{
		super.update(elapsed);
		if (finished) return;

		if (!armed)
		{
			// 先把当前 phase 画出来，下一帧再执行
			label.text = 'CNE 启动中  phase ' + phase + '/' + CneEntry.PHASES + '\n' + CneEntry.phaseName(phase) + '\n\n' + CneDebug.dump();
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
			label.text = 'CNE 启动失败 @ phase ' + phase + ' (' + cost + 'ms)\n' + CneEntry.phaseName(phase) + '\n\n' + err;
			finished = true;
			return;
		}

		if (done)
		{
			label.text = 'CNE 启动完成，正在切进 PlayState…';
			finished = true;
			CneEntry.switchToPending();
			return;
		}

		phase++;
		label.text = 'phase ' + (phase - 1) + ' 完成 ' + cost + 'ms\n\n' + CneDebug.dump();
	}
}

#end
