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
 * 临时诊断层（黑屏排查用）：在 CNE PlayState 的 HUD 相机上叠一段状态文本，
 * 把「舞台/角色/相机/时间轴」的关键值直接显示在屏幕上，不用 adb 也能看。
 * 排查结束后把 `enabled` 置 false 或删掉整个类即可。
 */
class CneDebug
{
	public static var enabled:Bool = true;

	static var txt:FlxText;
	static var frames:Int = 0;
	static var started:Float = 0;

	public static function init(state:FlxState, ?cam:FlxCamera):Void
	{
		if (!enabled) return;

		if (started == 0) started = FlxG.game != null ? FlxG.game.ticks : 0;

		var target = cam != null ? cam : state.camera;

		txt = new FlxText(2, 2, FlxG.width - 4, "CNE create ok", 11);
		txt.color = FlxColor.YELLOW;
		txt.borderStyle = FlxTextBorderStyle.OUTLINE;
		txt.borderSize = 1.5;
		txt.borderColor = FlxColor.BLACK;
		txt.wordWrap = true;
		txt.scrollFactor.set(0, 0);
		txt.cameras = [target];
		state.add(txt);
	}

	public static function tick(state:funkin.game.PlayState):Void
	{
		if (!enabled || txt == null) return;
		frames++;

		var sb = new StringBuf();
		sb.add('CNE diag  f=$frames  t=' + Std.int((FlxG.game.ticks - started)) + 'ms\n');

		sb.add('song=' + safe(() -> (funkin.game.PlayState.SONG == null ? "NULL" : funkin.game.PlayState.SONG.meta.name)));
		sb.add('  stage=' + safe(() -> Std.string(state.curStage)) + '\n');

		sb.add('stageObj=' + safe(() -> {
			if (state.stage == null) return "NULL";
			var n = 0;
			for (k in state.stage.stageSprites.keys()) n++;
			return Std.string(n) + ' zoom=' + state.stage.defaultZoom;
		});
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
		t.text = 'CNE 异常 @ $where\n\n' + Std.string(e) + '\n\n' + shortStack();
		state.add(t);
	}

	public static function errorState(e:Dynamic, where:String):FlxState
	{
		var s = new CneErrorState();
		s.msg = 'CNE 起不来 @ $where\n\n' + Std.string(e) + '\n\n' + shortStack();
		return s;
	}

	static function shortStack():String
	{
		var st = haxe.CallStack.exceptionStack();
		var out = "";
		var n = 0;
		for (it in st)
		{
			if (n++ > 6) break;
			switch (it)
			{
				case FilePos(s, file, line, _) if (s != null):
					out += '→ ' + s + ' ' + file + '#' + line + '\n';
				case FilePos(_, file, line, _):
					out += '→ ' + file + '#' + line + '\n';
				default:
			}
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
