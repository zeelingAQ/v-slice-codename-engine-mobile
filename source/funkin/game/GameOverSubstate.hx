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
		Conductor.changeBPM(gameOverSongBPM);
		cancelConductorUpdate = true;

		DiscordUtil.call("onGameOver", []);
		gameoverScript.call("postCreate");
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		gameoverScript.callOne("update", elapsed);

		if (__cancelDefault)
			return;

		if (controls.ACCEPT) endBullshit();
		if (controls.BACK) exit();

		if (!isEnding && ((lossSFX == null || !lossSFX.playing) || (character.getAnimName() == "firstDeath" && character.isAnimFinished())) && (FlxG.sound.music == null || !FlxG.sound.music.playing))
		{
			var event = new CancellableEvent();
			gameoverScript.callOne("deathStart", event);

			if (event.cancelled) return;

			// 同理，死亡后循环音乐 gameOver.ogg 也在 shared/music/gameplay/gameover/ 下。
			var loopPath = Paths.music(gameOverSong);
			if (!Assets.exists(loopPath))
				loopPath = Paths.music('gameplay/gameover/gameOver', 'shared');
			CoolUtil.playMusic(loopPath, false, 1, true, Flags.DEFAULT_BPM);
			if (character.hasAnimation("deathLoop")) character.playAnim("deathLoop", true, DANCE);
			cancelConductorUpdate = false;

			gameoverScript.call("postDeathStart");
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

	var isEnding:Bool = false;

	function endBullshit():Void
	{
		if (isEnding)
			return;
		isEnding = true;

		var event = new CancellableEvent();
		gameoverScript.callOne('onEnd', event);

		if (event.cancelled)
			return;

		if (character.hasAnimation('deathConfirm')) character.playAnim('deathConfirm', true);
		if (FlxG.sound.music != null)
			FlxG.sound.music.stop();
		FlxG.sound.music = null;

		// gameOverEnd 在 V-Slice 包里是 music 资源（shared/music/gameplay/gameover/gameOverEnd.ogg），
		// 不在 sounds/ 下，两处都试一次。
		var retryPath = Paths.sound(retrySFX);
		if (!Assets.exists(retryPath))
			retryPath = Paths.music('gameplay/gameover/gameOverEnd', 'shared');
		var sound = FlxG.sound.play(retryPath);

		// retry 音效缺失时 FlxG.sound.play 可能返回 null，这里不能再直接取 length。
		var secsLength:Float = (sound == null) ? 0 : (sound.length / 1000);
		var waitTime = 0.7;
		var fadeOutTime = secsLength - 0.7;

		if (fadeOutTime < 0.5)
		{
			fadeOutTime = (secsLength > 0.5) ? secsLength : 0.5;
			waitTime = 0;
		}

		new FlxTimer().start(waitTime, function(tmr:FlxTimer)
		{
			FlxG.camera.fade(FlxColor.BLACK, fadeOutTime, false, __restart);
		});

		// camera fade 的完成回调依赖相机被正常 update；在子状态/自定义相机路径下它可能永远不触发，
		// 表现为「按 ENTER 后停在死亡动画上不动」。这里加一个硬超时兜底，保证一定会重开。
		new FlxTimer().start(waitTime + fadeOutTime + 1.0, function(tmr:FlxTimer) __restart());
	}

	// 防止 fade 回调和超时兜底同时触发导致 switchState 被调用两次。
	var __restarted:Bool = false;

	function __restart() {
		if (__restarted) return;
		__restarted = true;
		MusicBeatState.skipTransOut = true;
		FlxG.switchState(new PlayState());
	}

	function exit()
	{
		var event = new CancellableEvent();
		gameoverScript.callOne('onReturnToMenu', event);

		if (event.cancelled)
			return;

		if (PlayState.chartingMode && Charter.undos.unsaved) game.saveWarn(false);
		else {
			if (Charter.instance != null) Charter.instance.__clearStatics();

			if (FlxG.sound.music != null) FlxG.sound.music.stop();

			FlxG.switchState(PlayState.isStoryMode ? new StoryMenuState() : new FreeplayState());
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