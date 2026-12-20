package funkin.game;

import flixel.sound.FlxSound;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import funkin.backend.scripting.Script;
import funkin.backend.scripting.events.CancellableEvent;
import funkin.backend.scripting.events.gameover.*;
import funkin.backend.system.Conductor;
import funkin.editors.charter.Charter;
import funkin.menus.FreeplayState;
import funkin.menus.StoryMenuState;
import funkin.menus.ui.Alphabet;
import funkin.ui.mainmenu.MainMenuState;

class GameOverSubstate extends MusicBeatSubstate
{
	var character:Character;

	public var characterName:String;
	public var gameOverSong:String;
	public var gameOverSongBPM:Float;
	public var lossSFXName:String;
	public var retrySFX:String;
	public var player:Bool;

	var camFollow:FlxObject;

	public static var script:String = Flags.DEFAULT_GAMEOVER_SCRIPT;

	public var gameoverScript:Script;
	public var game:PlayState = PlayState.instance; // shortcut
	public static var instance:GameOverSubstate = null;

	private var __cancelDefault:Bool = false;

	var x:Float = 0;
	var y:Float = 0;

	public var lossSFX:FlxSound;

	// CNE 原版死亡界面只有「按 Enter 重开」，屏幕上没有任何提示，看起来就像卡死。
	// 这里补一个显式菜单：上下选择、Enter 确认、Esc 退出。
	var grpMenu:FlxTypedGroup<Alphabet>;
	var menuItems:Array<String> = ["RETRY", "EXIT"];
	var curSelected:Int = 0;

	// 阶段：0=播死亡动画，1=等待输入，2=确认重开中
	var __phase:Int = 0;
	var __phaseTime:Float = 0;
	var __confirmTime:Float = 0;
	var __inputLock:Float = 0.35;

	public function new(x:Float, y:Float, ?character:String, player:Bool = true, ?gameOverSong:String, ?lossSFX:String, ?retrySFX:String)
	{
		super();
		this.x = x;
		this.y = y;
		this.player = player;
		this.characterName = character != null ? character : Flags.DEFAULT_GAMEOVER_CHARACTER;
		this.gameOverSong = gameOverSong != null ? gameOverSong : Flags.DEFAULT_GAMEOVER_MUSIC;
		this.lossSFXName = lossSFX != null ? lossSFX : Flags.DEFAULT_GAMEOVERSFX_SOUND;
		this.retrySFX = retrySFX != null ? retrySFX : Flags.DEFAULT_GAMEOVEREND_SOUND;
	}

	public override function create()
	{
		super.create();

		if (FlxG.sound.music != null)
			FlxG.sound.music.stop();

		gameoverScript = Script.create(Paths.script(script));
		gameoverScript.setParent(instance = this);
		gameoverScript.load();

		var event = EventManager.get(GameOverCreationEvent).recycle(x, y, characterName, player, gameOverSong, gameOverSongBPM, lossSFXName, retrySFX);
		gameoverScript.callOne('create', event);

		x = event.x;
		y = event.y;
		characterName = event.character;
		player = event.player;
		gameOverSong = event.gameOverSong;
		gameOverSongBPM = event.bpm;
		lossSFXName = event.lossSFX;
		retrySFX = event.retrySFX;

		if (__cancelDefault = event.cancelled)
			return;

		character = new Character(x, y, characterName, player);
		character.danceOnBeat = false;
		#if CNE_GAME funkin.cne.CneLog.write('gameover: char ' + characterName + ' firstDeath=' + character.hasAnimation('firstDeath')); #end
		// 模组里没有 bf-dead 这类角色时，Character 会退化成占位立绘（没有动画），
		// 这时直接 playAnim 只会刷警告，所以先判断动画是否存在。
		if (character.hasAnimation('firstDeath')) character.playAnim('firstDeath');
		add(character);

		var camPos = character.getCameraPosition();
		camFollow = new FlxObject(camPos.x, camPos.y, 1, 1);
		add(camFollow);
		FlxG.camera.target = camFollow;

		// 模组/资源包可能没有 gameOver 音效，Paths.sound 会落到 NULL 资源上，
		// 这时 FlxG.sound.play 可能返回 null，后续 lossSFX.playing 会直接空引用。
		// CNE 的音效名是 gameOverSFX（sounds/gameOverSFX.ogg），但 V-Slice 的发布包里没有这个文件，
		// 死亡音效实际在 shared/sounds/gameplay/gameover/fnf_loss_sfx.ogg，缺哪个就换另一个。
		var lossPath = Paths.sound(lossSFXName);
		if (!Assets.exists(lossPath))
			lossPath = Paths.sound('gameplay/gameover/fnf_loss_sfx', 'shared');
		lossSFX = FlxG.sound.play(lossPath);
		if (lossSFX == null) funkin.cne.CneLog.write('gameover: lossSFX missing (' + lossPath + ')');

		// gameOverSongBPM 在本工程里从来没有被赋值过（PlayState.gameOver 传进来的是 null），
		// 直接丢给 Conductor.changeBPM 会变成 0，15000/0 算出来的 step 是 Inf，
		// floorInt 之后可能是 INT_MAX，step 分发那边 `for (i in oldStep...curStep)` 会直接把主线程卡死。
		if (gameOverSongBPM <= 0 || !Math.isFinite(gameOverSongBPM))
			gameOverSongBPM = 100;
		Conductor.changeBPM(gameOverSongBPM);
		cancelConductorUpdate = true;

		grpMenu = new FlxTypedGroup<Alphabet>();
		add(grpMenu);
		for (i in 0...menuItems.length)
		{
			var label:Alphabet = new Alphabet(90, 430, menuItems[i], true);
			label.isMenuItem = true;
			// 死亡界面相机会跟到 bf-dead 身上，菜单要固定在屏幕上。
			label.scrollFactor.set(0, 0);
			label.targetY = i;
			grpMenu.add(label);
		}
		changeSelection(0);

		DiscordUtil.call("onGameOver", []);
		gameoverScript.call("postCreate");
		#if CNE_GAME funkin.cne.CneLog.write('gameover: ready, bpm=' + gameOverSongBPM); #end
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		gameoverScript.callOne("update", elapsed);

		if (__cancelDefault)
			return;

		__phaseTime += elapsed;
		if (__inputLock > 0) __inputLock -= elapsed;

		// 阶段推进完全靠 elapsed 自己算，不再依赖 FlxG.sound.music 的状态、
		// FlxTimer 或相机淡出回调 —— 死亡后停住就是卡在这些外部条件上。
		if (__phase == 0)
		{
			var animDone:Bool = (character == null || !character.hasAnimation('firstDeath') || character.isAnimFinished());
			var sfxDone:Bool = (lossSFX == null || !lossSFX.playing);
			if ((animDone && sfxDone) || __phaseTime > 4.0) startDeathLoop();
		}
		else if (__phase == 2)
		{
			__confirmTime += elapsed;
			if (__confirmTime > 1.3) restart();
		}

		if (__phase != 2)
		{
			var upP = controls.UP_P;
			var downP = controls.DOWN_P;
			if (upP || downP) changeSelection((upP ? -1 : 0) + (downP ? 1 : 0));

			if (__inputLock <= 0)
			{
				if (controls.ACCEPT) selectOption();
				else if (controls.BACK) exitToMenu();
				else if (FlxG.keys.justPressed.ESCAPE) exitToMenu();
				else if (FlxG.keys.justPressed.R) confirmRetry();
			}
		}
	}

	function startDeathLoop()
	{
		__phase = 1;
		__phaseTime = 0;

		// 死亡后循环音乐 gameOver.ogg 在 shared/music/gameplay/gameover/ 下。
		var loopPath = Paths.music(gameOverSong);
		if (!Assets.exists(loopPath))
			loopPath = Paths.music('gameplay/gameover/gameOver', 'shared');
		try
		{
			CoolUtil.playMusic(loopPath, false, 1, true, Flags.DEFAULT_BPM);
		}
		catch (e:Dynamic)
		{
			funkin.cne.CneLog.write('gameover: loop music failed (' + e + ')');
		}

		// playMusic 内部会 Conductor.reset()，bpm 会被重置，这里重新设回死亡曲的 BPM。
		if (gameOverSongBPM > 0) Conductor.changeBPM(gameOverSongBPM);

		if (character != null && character.hasAnimation("deathLoop")) character.playAnim("deathLoop", true, DANCE);
		cancelConductorUpdate = false;

		gameoverScript.call("postDeathStart");
		#if CNE_GAME funkin.cne.CneLog.write('gameover: loop started'); #end
	}

	function confirmRetry()
	{
		if (__phase == 2) return;
		__phase = 2;
		__confirmTime = 0;

		if (character != null && character.hasAnimation('deathConfirm')) character.playAnim('deathConfirm', true);

		if (FlxG.sound.music != null)
		{
			FlxG.sound.music.stop();
			FlxG.sound.music = null;
		}

		// gameOverEnd 在 V-Slice 包里是 music 资源（shared/music/gameplay/gameover/gameOverEnd.ogg），
		// 不在 sounds/ 下，两处都试一次。
		var retryPath = Paths.sound(retrySFX);
		if (!Assets.exists(retryPath))
			retryPath = Paths.music('gameplay/gameover/gameOverEnd', 'shared');
		try
		{
			FlxG.sound.play(retryPath);
		}
		catch (e:Dynamic)
		{
			funkin.cne.CneLog.write('gameover: retry sfx failed (' + e + ')');
		}

		#if CNE_GAME funkin.cne.CneLog.write('gameover: retry confirmed'); #end
	}

	function selectOption()
	{
		if (curSelected == 0) confirmRetry();
		else exitToMenu();
	}

	function changeSelection(change:Int = 0):Void
	{
		if (grpMenu == null) return;
		curSelected = FlxMath.wrap(curSelected + change, 0, menuItems.length - 1);
		for (i=>item in grpMenu.members)
		{
			item.targetY = i - curSelected;
			item.alpha = (i == curSelected) ? 1 : 0.6;
		}
	}

	override function beatHit(curBeat:Int)
	{
		super.beatHit(curBeat);
		gameoverScript.callOne("beatHit", curBeat);
	}

	override function stepHit(curStep:Int)
	{
		super.stepHit(curStep);
		gameoverScript.callOne("stepHit", curStep);
	}

	// 防止 switchState 被调用两次
	var __restarted:Bool = false;

	function restart()
	{
		if (__restarted) return;
		__restarted = true;

		try
		{
			FlxG.camera.stopFX();
		}
		catch (e:Dynamic) {}

		MusicBeatState.skipTransOut = true;
		#if CNE_GAME funkin.cne.CneLog.write('gameover: restarting song'); #end
		FlxG.switchState(new PlayState());
	}

	function exitToMenu()
	{
		var event = new CancellableEvent();
		gameoverScript.callOne('onReturnToMenu', event);

		if (event.cancelled)
			return;

		if (PlayState.chartingMode && Charter.undos.unsaved) game.saveWarn(false);
		else
		{
			if (Charter.instance != null) Charter.instance.__clearStatics();

			if (FlxG.sound.music != null) FlxG.sound.music.stop();

			// 和暂停菜单的退出保持一致：CNE 的 FreeplayState 在这套资源下扫不到歌，只能回 V-Slice 主菜单。
			CoolUtil.playMenuSong();
			FlxG.switchState(new MainMenuState());
		}
	}

	override function destroy()
	{
		gameoverScript.call("destroy");
		gameoverScript.destroy();

		super.destroy();
		instance = null;
	}
}
