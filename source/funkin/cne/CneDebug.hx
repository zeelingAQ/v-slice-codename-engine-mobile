package funkin.cne;

#if CNE_GAME

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxState;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextBorderStyle;
import flixel.util.FlxColor;
import funkin.backend.system.Conductor;

/**
 * 临时诊断层（黑屏排查用）。
 *
 * 关键点：文字挂在**自己新建的相机**上，不依赖游戏相机 —— 游戏相机 zoom/scroll 被算坏、
 * 或被别的东西挡住时，这行字仍然看得见。排查结束把 enabled 置 false 或删掉本类即可。
 */
class CneDebug
{
	public static var enabled:Bool = true;

	/** 已经走过的启动步骤（最多保留最后 10 条），用来判断「卡在哪一步」 */
	public static var steps:Array<String> = [];

	static var txt:FlxText;
	static var cam:FlxCamera;
	static var started:Float = 0;
	static var frames:Int = 0;

	public static function init(state:FlxState):Void
	{
		if (!enabled || txt != null) return;

		if (started == 0) started = (FlxG.game != null) ? FlxG.game.ticks : 0;

		cam = new FlxCamera(0, 0, FlxG.width, FlxG.height, 1);
		cam.bgColor.alpha = 0;
		cam.scroll.set(0, 0);
		FlxG.cameras.add(cam, false);

		txt = new FlxText(2, 2, FlxG.width - 4, "CNE diag: init", 11);
		txt.color = FlxColor.YELLOW;
		txt.borderStyle = FlxTextBorderStyle.OUTLINE;
		txt.borderSize = 1.5;
		txt.borderColor = FlxColor.BLACK;
		txt.wordWrap = true;
		txt.scrollFactor.set(0, 0);
		txt.cameras = [cam];
		state.add(txt);

		CneLog.write('init: diag camera+text added');

		refresh();
	}

	/** 换歌/换状态时清掉旧对象，避免诊断文本残留在上一个 state 上 */
	public static function reset():Void
	{
		txt = null;
		cam = null;
		steps = [];
	}

	public static function step(s:String):Void
	{
		CneLog.write('STEP ' + s + '  @' + elapsed() + 'ms');
		steps.push(s);
		while (steps.length > 10) steps.shift();
		refresh();
	}

	public static function dump():String
	{
		if (steps.length == 0) return "(no step)";
		return steps.join('\n');
	}

	static function elapsed():Int
	{
		var now = (FlxG.game != null) ? FlxG.game.ticks : 0;
		return Std.int(now - started);
	}

	static function refresh():Void
	{
		if (txt == null) return;
		var sb = new StringBuf();
		sb.add('CNE diag  t=' + elapsed() + 'ms  f=' + frames + '\n');
		sb.add(dump());
		txt.text = sb.toString();
	}

	public static function tick(state:funkin.game.PlayState):Void
	{
		if (!enabled || txt == null) return;
		frames++;
		if (frames == 1) CneLog.write('update: first frame reached, t=' + elapsed() + 'ms');

		var sb = new StringBuf();
		sb.add('CNE diag  f=' + frames + '  t=' + elapsed() + 'ms\n');
		sb.add('steps: ' + steps.length + '\n');
		sb.add(dump() + '\n');

		sb.add('song=' + safe(() -> (funkin.game.PlayState.SONG == null ? "NULL" : funkin.game.PlayState.SONG.meta.name)));
		sb.add('  stage=' + safe(() -> Std.string(state.curStage)) + '\n');

		sb.add('stageObj=' + safe(() -> stageInfo(state)));
		sb.add('  dad=' + safe(() -> (state.dad == null ? "NULL" : state.dad.curCharacter)) + '\n');

		sb.add('bf=' + safe(() -> (state.boyfriend == null ? "NULL" : state.boyfriend.curCharacter)));
		sb.add('  gf=' + safe(() -> (state.gf == null ? "NULL" : state.gf.curCharacter)) + '\n');

		sb.add('strums=' + safe(() -> Std.string(state.strumLines.length)));
		sb.add('  camHUD=' + (state.camHUD != null ? "ok" : "NULL") + '\n');

		sb.add('camN=' + safe(() -> Std.string(FlxG.cameras.list.length)));
		sb.add('  size=' + FlxG.width + 'x' + FlxG.height + '\n');

		sb.add('zoom=' + safe(() -> Std.string(FlxG.camera.zoom)));
		sb.add('  scroll=' + safe(() -> FlxG.camera.scroll.x + ',' + FlxG.camera.scroll.y) + '\n');

		sb.add('songPos=' + safe(() -> Std.string(Conductor.songPosition)));
		sb.add('  step=' + safe(() -> Std.string(Conductor.curStep)) + '\n');

		sb.add('music=' + safe(() -> (FlxG.sound.music == null ? "NULL" : "ok")));
		sb.add('  playing=' + safe(() -> ((FlxG.sound.music != null && FlxG.sound.music.playing) ? "yes" : "no")));

		txt.text = sb.toString();
	}

	static function stageInfo(state:funkin.game.PlayState):String
	{
		if (state.stage == null) return "NULL";
		var n = 0;
		for (k in state.stage.stageSprites.keys()) n++;
		return Std.string(n) + ' n zoom=' + state.stage.defaultZoom;
	}

	public static function fatal(state:FlxState, e:Dynamic, where:String):Void
	{
		var bg = new FlxSprite(0, 0).makeGraphic(Std.int(FlxG.width), Std.int(FlxG.height), FlxColor.BLACK);
		bg.scrollFactor.set(0, 0);
		bg.cameras = [state.camera];
		state.add(bg);

		var t = new FlxText(6, 40, FlxG.width - 12, "", 12);
		t.color = FlxColor.RED;
		t.wordWrap = true;
		t.scrollFactor.set(0, 0);
		t.cameras = [state.camera];
		t.text = 'CNE CRASH @ $where\n\n' + Std.string(e) + '\n\n' + stackTail();
		state.add(t);
	}

	public static function errorState(e:Dynamic, where:String):FlxState
	{
		var s = new CneErrorState();
		s.msg = 'CNE FAILED TO START @ $where\n\n' + Std.string(e) + '\n\n' + stackTail();
		return s;
	}

	public static function stackTail():String
	{
		var lines = haxe.CallStack.toString(haxe.CallStack.exceptionStack()).split('\n');
		var out = "";
		var i = 0;
		for (l in lines)
		{
			if (i++ > 8) break;
			out += l + '\n';
		}
		return out;
	}

	static inline function safe(f:Void->String):String
	{
		try
		{
			return f();
		}
		catch (e:Dynamic)
		{
			return 'ERR:' + Std.string(e);
		}
	}
}

class CneErrorState extends FlxState
{
	public var msg:String = "";

	override public function create():Void
	{
		super.create();
		var bg = new FlxSprite(0, 0).makeGraphic(Std.int(FlxG.width), Std.int(FlxG.height), FlxColor.BLACK);
		bg.scrollFactor.set(0, 0);
		add(bg);
		var t = new FlxText(6, 40, FlxG.width - 12, msg, 12);
		t.color = FlxColor.RED;
		t.wordWrap = true;
		t.scrollFactor.set(0, 0);
		add(t);
	}
}

#end
