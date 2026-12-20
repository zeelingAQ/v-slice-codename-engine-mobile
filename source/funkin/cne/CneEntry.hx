package funkin.cne;

#if CNE_GAME

import flixel.FlxG;
import flixel.FlxState;
import funkin.backend.chart.ChartData;
import funkin.backend.chart.ChartData.ChartStrumLine;
import funkin.backend.chart.ChartData.ChartStrumLineType;
import funkin.backend.chart.ChartData.ChartMetaData;
import funkin.backend.chart.ChartData.ChartNote;
import funkin.backend.chart.ChartData.ChartEvent;
import funkin.play.song.Song.SongDifficulty;

/**
 * 双系统入口（B 批）。
 *
 * 职责只有三件：
 *  1. 判断"当前这个模组是不是 CNE 模组"（看 mods/ 下有没有 data/cne/，以及这首歌的舞台 XML 在不在）；
 *  2. 把 V-Slice 已经解析好的谱面（SongDifficulty）转成 CNE 的 ChartData；
 *  3. 把 CNE 的 PlayState 拉起来，让位置/相机/动画全部由 CNE 自己算。
 *
 * 这一层不做坐标换算，也不读 CNE 格式的谱面 —— 一份谱面两套引擎读，是这个类的全部意义。
 */
class CneEntry
{
  /** 探测到的 CNE modpack 目录名（mods/ 下的一级目录），null = 当前不是 CNE 模组 */
  public static var cneMod:Null<String> = null;

  /** 当前是否已经接管到 CNE 的 PlayState */
  public static var active:Bool = false;

  /** V-Slice 侧解析出的音频虚拟路径，交给 CNE 的 Paths 直接使用（CNE 自己的 songs/<name>/song/ 布局与 V-Slice 不同） */
  public static var instPath:Null<String> = null;
  public static var voicesPath:Null<String> = null;

  static var probed:Bool = false;

  /**
   * 探测 CNE 模组。只看目录结构，不读任何配置，保证不依赖 Polymod 的加载顺序。
   */
  public static function probe():Null<String>
  {
    if (probed) return cneMod;
    probed = true;

    #if sys
    var root = './mods';
    if (sys.FileSystem.exists(root) && sys.FileSystem.isDirectory(root))
    {
      var fallback:Null<String> = null;
      for (m in sys.FileSystem.readDirectory(root))
      {
        var base = '$root/$m';
        if (!sys.FileSystem.isDirectory(base)) continue;

        // CNE 2.x：data/cne 或 data/config/modpack.ini
        if (sys.FileSystem.exists('$base/data/cne') || sys.FileSystem.exists('$base/data/config/modpack.ini'))
        {
          cneMod = m;
          return cneMod;
        }

        // 老布局的 CNE 模组（qt 这种）：谱面直接是 CNE 格式的 songs/<id>/meta.json + songs/<id>/charts/<diff>.json，
        // 但没有 data/cne。以前只看 data/cne，这种模组整个会被判成「不是 CNE 模组」，
        // 于是既不进 CNE 分支、V-Slice 又找不到 <id>-chart.json —— 这就是「模组谱面读不了」的根因。
        if (fallback == null && hasCneSongFolder(base)) fallback = m;
      }
      if (fallback != null)
      {
        cneMod = fallback;
        return cneMod;
      }
    }
    #end
    return null;
  }

  /** mods/<mod>/songs/<id>/meta.json + charts/<diff>.json（CNE 谱面格式）是否存在 */
  static function hasCneSongFolder(base:String):Bool
  {
    #if sys
    var songsDir = '$base/songs';
    if (!sys.FileSystem.exists(songsDir) || !sys.FileSystem.isDirectory(songsDir)) return false;
    try
    {
      for (d in sys.FileSystem.readDirectory(songsDir))
      {
        if (!sys.FileSystem.isDirectory('$songsDir/$d')) continue;
        if (!sys.FileSystem.exists('$songsDir/$d/meta.json')) continue;
        if (sys.FileSystem.exists('$songsDir/$d/charts')) return true;
      }
    }
    catch (e:Dynamic) {}
    #end
    return false;
  }

  public static function hasCneStage(stage:String):Bool
  {
    #if sys
    if (cneMod == null || stage == null || stage == '') return false;

    var dirs:Array<String> = ['./mods/$cneMod/data/cne/stages', './mods/$cneMod/data/stages'];
    var wanted:String = stage.toLowerCase();
    for (dir in dirs)
    {
      if (!sys.FileSystem.exists(dir) || !sys.FileSystem.isDirectory(dir)) continue;
      if (sys.FileSystem.exists('$dir/$stage.xml')) return true;
      try
      {
        for (f in sys.FileSystem.readDirectory(dir))
          if (f.toLowerCase() == wanted + '.xml') return true;
      }
      catch (e:Dynamic) {}
    }
    return false;
    #else
    return false;
    #end
  }

  /**
   * 这首歌该不该进 CNE 分支。
   * 三个条件：开关允许、模组里有 data/cne/、这首歌用的舞台在 data/cne/stages/ 里真有 XML。
   * 第三条是关键 —— 舞台 XML 缺了，CNE 的 Stage 建不出来，硬进会白屏。
   */
  public static function shouldUseCne(diff:Null<SongDifficulty>):Bool
  {
    if (diff == null) return false;
    if (!funkin.Preferences.cneCompat) return false;
    if (probe() == null) return false;
    return hasCneStage(diff.stage);
  }

  static var booted:Bool = false;

  /**
   * CNE 侧的运行前置全部由 CNE 自己的 `Main.loadGameSettings()` 建立
   * （`Paths.assetsTree`、`Paths.init()`、Conductor、EventManager、Options、FunkinSave、ModsFolder）。
   * 我们是从 V-Slice 的 LoadingState 横插进 CNE 的 PlayState，没走过 CNE 的 Main，
   * 所以这里必须补一次；否则 `Paths.getFolderContent()` 会直接踩 `assetsTree == null`。
   */
  public static function bootstrap():Void
  {
    if (booted) return;
    booted = true;

    // 先探测模组：老布局（无 data/cne、只有 songs/<id>/charts）的模组也要认出来，
    // 否则下面根本不会挂载它，模组的歌/谱面就永远读不到。
    probe();

    #if !android CneLog.startWatchdog(); #end

    funkin.backend.system.Main.loadGameSettings();

    var tree = funkin.backend.assets.Paths.assetsTree;
    if (tree == null) return;

    // 等价于 CNE 的 MainState.create() 里重建资源树 + 装载当前模组的那一段
    tree.reset();
    funkin.backend.assets.ModsFolder.currentModFolder = cneMod;
    if (cneMod != null)
    {
      var lib = funkin.backend.assets.ModsFolder.loadModLib(funkin.backend.assets.ModsFolder.modsPath + cneMod, cneMod);
      if (lib != null) tree.addLibrary(lib);
    }

    funkin.backend.system.Flags.load();

    // CNE 的语言表只在它自己的 MainState.create() 里初始化；V-Slice 直进 CNE PlayState 时那段不会跑，
    // stringMap 恒空，UI 就会原样显示 {pause.resume} 这类 key。这里补上语言扫描与加载。
    try
    {
      funkin.backend.utils.TranslationUtil.findAllLanguages();
      funkin.backend.utils.TranslationUtil.setLanguage(funkin.backend.system.Flags.DISABLE_LANGUAGES ? funkin.backend.system.Flags.DEFAULT_LANGUAGE : null);
      funkin.cne.CneLog.write('bootstrap: language=' + funkin.backend.utils.TranslationUtil.curLanguage);
    }
    catch (e:Dynamic)
      funkin.cne.CneLog.write('bootstrap: translations failed (' + e + ')');

    // 启动时也把 CNE Options 里那几项重叠值推给 V-Slice Preferences，保证两边一开始就一致
    funkin.cne.CnePrefsBridge.optionsToPreferences();

    // 模组是这个时候才挂好的：重建资源后缀索引，并清掉启动早期那些“查不到”的路径缓存，
    // 否则模组里的歌（谱面/关卡/角色）会一直按内置前缀去找，找不着。
    funkin.cne.CneModAssets.refresh();
    funkin.Paths.clearPathCache();

    // 两个注册表可能在这之前就已经扫过一遍（那时还没挂模组 / 前缀还没对上），重扫一次，
    // 模组里的歌与关卡才会出现在 Freeplay 里。
    try
    {
      funkin.data.song.SongRegistry.instance.loadEntries();
      funkin.data.story.level.LevelRegistry.instance.loadEntries();
      funkin.cne.CneLog.write('bootstrap: registries rescanned for mods');
    }
    catch (e:Dynamic)
      funkin.cne.CneLog.write('bootstrap: registry rescan failed (' + e + ')');

    // V-Slice 直进 CNE PlayState 时 CNE 的 Main.init 不会跑，存档从没被 bind 过，
    // 歌一结速 setSongHighscore -> flush 就会在 save.data 上空引用，这里补上初始化。
    #if REGION funkin.savedata.FunkinSave.init(); #end
  }

  /**
   * V-Slice 的歌名与 CNE 模组里 `songs/<name>/` 的目录名不一定一致（模组里常见 `cne-xxx` 前缀）。
   * 这里按「精确 → 包含 → 唯一候选」的顺序找一个能对上 Inst 的目录名。
   */
  static function resolveSongName(id:String):String
  {
    #if sys
    if (cneMod == null) return id;

    var root = '${funkin.backend.assets.ModsFolder.modsPath}$cneMod/songs';
    if (!sys.FileSystem.exists(root) || !sys.FileSystem.isDirectory(root)) return id;

    var found:Array<String> = [];
    for (d in sys.FileSystem.readDirectory(root))
    {
      if (!sys.FileSystem.isDirectory('$root/$d')) continue;
      if (sys.FileSystem.exists('$root/$d/Inst.ogg') || sys.FileSystem.exists('$root/$d/song/Inst.ogg')) found.push(d);
    }

    if (found.contains(id)) return id;
    for (f in found) if (f.indexOf(id) != -1 || id.indexOf(f) != -1) return f;
    if (found.length == 1) return found[0];
    #end
    return id;
  }

  /**
   * SongDifficulty（V-Slice）→ ChartData（CNE）。
   *
   * 映射关系：
   *  - V-Slice 的 note.data 0-3 是玩家侧、4-7 是对手侧；CNE 用两条 strumLine + note.id(0-3)
   *  - time / length 单位都是毫秒，直接搬
   *  - 音色（noteStyle）先统一成普通音符（type = 0）
   */
  public static function buildChart(diff:SongDifficulty):ChartData
  {
    // 优先直接用模组里那份原始 CNE 谱面（songs/<id>/charts/<diff>.json）：
    // 音符类型、事件、每条 strumLine 的 keyCount/scrollSpeed 全部原样，不做二次重建。
    var original:Null<Dynamic> = null;
    try
    {
      original = funkin.cne.CneSong.readOriginalChart(diff.song.id, diff.difficulty);
    }
    catch (e:Dynamic)
      funkin.cne.CneLog.write('cne chart: read original failed ' + e);

    if (original != null)
    {
      var built:Null<ChartData> = buildChartFromOriginal(original, diff);
      if (built != null)
      {
        #if CNE_GAME
        funkin.cne.CneLog.write('cne chart: original ' + diff.difficulty + ' lines=' + built.strumLines.length
          + ' notes=' + countNotes(built) + ' events=' + built.events.length);
        #end
        return built;
      }
    }

    return buildChartFromVslice(diff);
  }

  static function countNotes(c:ChartData):Int
  {
    var n:Int = 0;
    for (l in c.strumLines) n += l.notes.length;
    return n;
  }

  static function numAt(o:Dynamic, k:String):Null<Float>
  {
    if (o == null) return null;
    var v:Dynamic = Reflect.field(o, k);
    if (v == null) return null;
    var f:Null<Float> = Std.parseFloat(Std.string(v));
    if (f == null || Math.isNaN(f)) return null;
    return f;
  }

  static function strAt(o:Dynamic, k:String):Null<String>
  {
    if (o == null) return null;
    var v:Dynamic = Reflect.field(o, k);
    if (v == null) return null;
    var s:String = Std.string(v);
    return s.length == 0 ? null : s;
  }

  static function asArray(v:Dynamic):Array<Dynamic>
  {
    if (v == null) return [];
    var a:Array<Dynamic> = cast v;
    return a == null ? [] : a;
  }

  /**
   * 原始 CNE 谱面 → ChartData（一一对应，不丢东西）。
   */
  static function buildChartFromOriginal(src:Dynamic, diff:SongDifficulty):Null<ChartData>
  {
    var lines:Array<Dynamic> = asArray(Reflect.field(src, 'strumLines'));
    if (lines.length == 0) return null;

    var outLines:Array<ChartStrumLine> = [];
    var seenPlayer:Bool = false;
    var seenOpp:Bool = false;

    for (i in 0...lines.length)
    {
      var line:Dynamic = lines[i];
      if (line == null) continue;

      var pos:Null<String> = strAt(line, 'position');
      var chars:Array<String> = [];
      for (c in asArray(Reflect.field(line, 'characters')))
      {
        var cs:Null<String> = c == null ? null : Std.string(c);
        if (cs != null && cs.length > 0) chars.push(cs);
      }

      var isPlayer:Bool = false;
      if (pos != null)
      {
        var p:String = pos.toLowerCase();
        isPlayer = (p == 'boyfriend' || p == 'bf' || p == 'player');
        if (!isPlayer && (p == 'dad' || p == 'opponent')) seenOpp = true;
        if (isPlayer) seenPlayer = true;
      }
      else
      {
        var rawType:Null<Float> = numAt(line, 'type');
        isPlayer = (rawType != null && Std.int(rawType) == 1);
        if (isPlayer) seenPlayer = true else seenOpp = true;
      }

      var notes:Array<ChartNote> = [];
      for (n in asArray(Reflect.field(line, 'notes')))
      {
        if (n == null) continue;
        var t:Null<Float> = numAt(n, 'time');
        var idf:Null<Float> = numAt(n, 'id');
        var typef:Null<Float> = numAt(n, 'type');
        var lenf:Null<Float> = numAt(n, 'sLen');
        notes.push({
          time: t == null ? 0 : t,
          id: idf == null ? 0 : Std.int(idf),
          type: typef == null ? 0 : Std.int(typef),
          sLen: lenf == null ? 0 : lenf
        });
      }
      notes.sort((a, b) -> (a.time > b.time) ? 1 : ((a.time < b.time) ? -1 : 0));

      var keyCount:Int = 4;
      var kc:Null<Float> = numAt(line, 'keyCount');
      if (kc != null && kc > 0) keyCount = Std.int(kc);

      var scroll:Null<Float> = numAt(line, 'scrollSpeed');

      var entry:ChartStrumLine = {
        characters: chars,
        type: isPlayer ? ChartStrumLineType.PLAYER : ChartStrumLineType.OPPONENT,
        notes: notes,
        position: pos == null ? (isPlayer ? 'player' : 'opponent') : pos,
        keyCount: keyCount
      };
      if (scroll != null) entry.scrollSpeed = scroll;
      outLines.push(entry);
    }

    if (outLines.length == 0) return null;

    // 谱面里没写 position 也没写 type 时，第一条当对手、第二条当玩家
    if (!seenPlayer && outLines.length >= 2)
    {
      outLines[1].type = ChartStrumLineType.PLAYER;
      outLines[1].position = 'player';
    }
    if (!seenOpp && outLines.length >= 1 && !seenPlayer)
      outLines[0].type = ChartStrumLineType.OPPONENT;

    var events:Array<ChartEvent> = [];
    for (e in asArray(Reflect.field(src, 'events')))
    {
      if (e == null) continue;
      var name:Null<String> = strAt(e, 'name');
      var time:Null<Float> = numAt(e, 'time');
      var params:Array<Dynamic> = asArray(Reflect.field(e, 'params'));
      if (name == null) continue;
      events.push({name: name, time: time == null ? 0 : time, params: params, global: false});
    }

    var noteTypes:Array<String> = [];
    for (nt in asArray(Reflect.field(src, 'noteTypes')))
    {
      if (nt == null) continue;
      noteTypes.push(Std.string(nt));
    }

    var meta:ChartMetaData = {
      name: resolveSongName(diff.song.id),
      displayName: diff.songName,
      bpm: diff.getStartingBPM(),
      difficulties: [diff.difficulty]
    };

    var stage:Null<String> = strAt(src, 'stage');
    var scrollSpeed:Null<Float> = numAt(src, 'scrollSpeed');

    var chart:ChartData = {
      strumLines: outLines,
      events: events,
      meta: meta,
      codenameChart: true,
      stage: stage == null ? diff.stage : stage,
      scrollSpeed: (scrollSpeed == null || scrollSpeed <= 0) ? diff.scrollSpeed : scrollSpeed,
      noteTypes: noteTypes
    };
    return chart;
  }

  /**
   * 兜底：没有原始 CNE 谱面时，从 V-Slice 的 SongDifficulty 重建。
   */
  static function buildChartFromVslice(diff:SongDifficulty):ChartData
  {
    var playerChars:Array<String> = [];
    var oppChars:Array<String> = [];

    if (diff.characters != null)
    {
      if (diff.characters.player != null && diff.characters.player != '') playerChars.push(diff.characters.player);
      if (diff.characters.opponent != null && diff.characters.opponent != '') oppChars.push(diff.characters.opponent);
    }

    var playerNotes:Array<ChartNote> = [];
    var oppNotes:Array<ChartNote> = [];

    var noteTypes:Array<String> = [];
    var kindIndex:Map<String, Int> = new Map<String, Int>();
    var maxLane:Int = 0;

    if (diff.notes != null)
    {
      for (n in diff.notes)
      {
        if (n == null) continue;
        var d:Int = n.data;
        var isOpp:Bool = (d >= 4);
        var lane:Int = isOpp ? (d - 4) : d;
        if (d > maxLane) maxLane = d;

        var kind:String = n.kind == null ? '' : n.kind;
        var typeIdx:Int = 0;
        if (kind != '')
        {
          if (!kindIndex.exists(kind))
          {
            typeIdx = noteTypes.length;
            kindIndex.set(kind, typeIdx);
            noteTypes.push(kind);
          }
          else
          {
            var got:Null<Int> = kindIndex.get(kind);
            typeIdx = (got == null) ? 0 : got;
          }
        }

        var note:ChartNote = {
          time: n.time,
          id: lane,
          type: typeIdx,
          sLen: n.length
        };
        if (isOpp) oppNotes.push(note) else playerNotes.push(note);
      }
    }

    playerNotes.sort((a, b) -> (a.time > b.time) ? 1 : ((a.time < b.time) ? -1 : 0));
    oppNotes.sort((a, b) -> (a.time > b.time) ? 1 : ((a.time < b.time) ? -1 : 0));

    var events:Array<ChartEvent> = [];
    if (diff.events != null)
    {
      for (e in diff.events)
      {
        if (e == null) continue;
        events.push({name: e.eventKind, time: e.time, params: [e.value], global: false});
      }
    }

    var meta:ChartMetaData = {
      name: resolveSongName(diff.song.id),
      displayName: diff.songName,
      bpm: diff.getStartingBPM(),
      difficulties: [diff.difficulty]
    };

    var keyCount:Int = 4;
    if (maxLane >= 12) keyCount = 8;

    return {
      strumLines: [
        {characters: oppChars, type: ChartStrumLineType.OPPONENT, notes: oppNotes, position: 'opponent', keyCount: keyCount},
        {characters: playerChars, type: ChartStrumLineType.PLAYER, notes: playerNotes, position: 'player', keyCount: keyCount}
      ],
      events: events,
      meta: meta,
      codenameChart: true,
      stage: diff.stage,
      scrollSpeed: diff.scrollSpeed,
      noteTypes: noteTypes
    };
  }

  // ───────── [probe] 黑屏排查：启动链拆成 3 个阶段，由 CneBootState 分帧驱动 ─────────

  public static var PHASES:Int = 3;

  /** 阶段失败时保留的错误文本（含调用栈尾部），CneBootState 直接画到屏幕上 */
  public static var lastError:Null<String> = null;

  static var pendingDiff:SongDifficulty = null;
  static var pendingChart:ChartData = null;
  static var pendingState:FlxState = null;

  public static function phaseName(i:Int):String
  {
    if (i == 0) return 'bootstrap: loadGameSettings / assetsTree / mods / Flags';
    if (i == 1) return 'buildChart: V-Slice chart -> CNE ChartData';
    if (i == 2) return 'new PlayState: construct CNE PlayState';
    return 'done';
  }

  /**
   * 拉起 CNE 的 PlayState。返回 FlxState，调用方直接 switchState。
   * 现在返回的是一个分帧执行器，用来在黑屏时把「卡在哪一步」显示出来。
   */
  public static function startCnePlayState(diff:SongDifficulty):FlxState
  {
    try {
      lastError = null;
      pendingDiff = diff;
      pendingChart = null;
      pendingState = null;
      return new funkin.cne.CneBootState();
    } catch (e:Dynamic) {
      return funkin.cne.CneDebug.errorState(e, 'CneEntry.startCnePlayState');
    }
  }

  /** 执行第 i 个阶段；返回 true 表示全部阶段完成 */
  public static function runPhase(i:Int):Bool
  {
    try {
      if (i == 0)
      {
        CneDebug.step('phase0 bootstrap start');
        bootstrap();
        CneDebug.step('phase0 bootstrap done');
      }
      else if (i == 1)
      {
        CneDebug.step('phase1 buildChart start');
        pendingChart = buildChart(pendingDiff);
        CneDebug.step('phase1 buildChart done');
      }
      else if (i == 2)
      {
        CneDebug.step('phase2 construct PlayState start');
        pendingState = __makePlayState(pendingDiff, pendingChart);
        CneDebug.step('phase2 construct PlayState done');
      }
      else
      {
        return true;
      }
    }
    catch (e:Dynamic)
    {
      CneDebug.step('phase' + i + ' threw');
      lastError = 'phase ' + i + ': ' + phaseName(i) + '\n\n' + Std.string(e) + '\n\n' + CneDebug.stackTail();
      CneLog.write('phase' + i + ' THROW ' + Std.string(e));
      CneLog.write(CneDebug.stackTail());
    }
    return false;
  }

  public static function switchToPending():Void
  {
    if (pendingState == null)
    {
      CneLog.write('switch: pendingState is NULL, abort');
      return;
    }
    try
    {
      CneLog.write('switch: FlxG.switchState(' + Type.getClassName(Type.getClass(pendingState)) + ')');
      FlxG.switchState(pendingState);
      CneLog.write('switch: requested, waiting for next frame');
    }
    catch (e:Dynamic)
    {
      lastError = 'switchToPending FAILED: ' + Std.string(e);
      CneLog.write('switch THROW ' + Std.string(e));
      CneLog.write(CneDebug.stackTail());
    }
  }

  static function __makePlayState(diff:SongDifficulty, chart:ChartData):FlxState
  {
    if (chart == null) chart = buildChart(diff);

    instPath = diff.getInstPath();
    active = true;

    funkin.game.PlayState.SONG = chart;
    funkin.game.PlayState.difficulty = diff.difficulty;
    funkin.game.PlayState.variation = diff.variation;
    funkin.game.PlayState.isStoryMode = false;
    funkin.game.PlayState.fromMods = (cneMod != null);

    return new funkin.game.PlayState();
  }
}

#end
