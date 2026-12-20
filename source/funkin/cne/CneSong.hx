package funkin.cne;

import funkin.Paths;
import funkin.data.story.level.LevelData;
import openfl.utils.AssetType;
import openfl.utils.Assets;
import StringTools;

/**
 * 让引擎直接读 CNE 的歌曲目录（`songs/<id>/` 那一套）。
 *
 * CNE 一首歌的目录长这样：
 *
 *   data/cne/songs/<id>/meta.json         显示名 / bpm / 难度 / customValues
 *   data/cne/songs/<id>/charts/<diff>.json 谱面（1.6.0，按 strumLine 分组）
 *   data/cne/songs/<id>/events.json        事件（转成 V-Slice 事件，见 CneEvents）
 *   songs/<id>/song/Inst.ogg               音频（比 V-Slice 多一层 song/）
 *
 * 本类不直接构造 `SongMetadata` / `SongChartData`，而是把 CNE 的数据**翻译成
 * V-Slice 的 JSON 文本**，再交给引擎原有的解析器。这样字段默认值、校验、
 * 迁移逻辑全部复用，不用重新实现一遍。
 *
 * 谱面映射：CNE 的 `strumLines[].notes[]` 拍平成 V-Slice 的
 * `notes[难度][] = {t, d, l}`，`t=time`、`l=sLen`、`d = 轨道号 + keyCount × strumLine 序号`。
 * strumLine 序号按 `position` 判定：dad/opponent → 0，boyfriend/bf → 1，girlfriend/gf → 2。
 */
class CneSong
{
  static inline var ROOT:String = 'cne/songs/';

  /**
   * 列出所有 CNE 歌曲 id（`data/cne/songs/<id>/meta.json` 存在即算）。
   */
  public static function listIds():Array<String>
  {
    // 先走全库后缀索引：模组里的歌挂载前缀不固定（assets/preload/... 或 mods/<mod>/...），
    // 按前缀扫会漏，按 `/songs/<id>/meta.json` 后半段扫不会漏。
    var result:Array<String> = CneModAssets.listCneSongIds();
    // 同时扫 cne/songs 和 CNE 原生的 songs/，移植模组时把整个目录放进来就能认。
    for (dir in ['cne/songs/', 'songs/'])
    {
      for (path in funkin.util.assets.DataAssets.listDataFilesInPath(dir, '.json'))
      {
        var parts:Array<String> = path.split('/');
        if (parts.length != 2) continue;
        if (parts[1] != 'meta') continue;
        if (!result.contains(parts[0])) result.push(parts[0]);
      }
    }
    return result;
  }

  // 歌曲文件双路径：先 cne/songs/<id>/<rel>，再 CNE 原生的 songs/<id>/<rel>
  static function songKey(id:String, rel:String):String
  {
    // 真实路径（可能是 assets/data/cne/songs/...、也可能是模组挂载后的任意前缀）
    var found:Null<String> = CneModAssets.find('songs/' + id + '/' + rel + '.json');
    if (found != null) return found;

    for (dir in ['cne/songs/', 'songs/'])
    {
      var key:String = dir + id + '/' + rel;
      if (Assets.exists(Paths.json(key), AssetType.TEXT)) return key;
    }
    return ROOT + id + '/' + rel;
  }

  public static function hasSong(id:String):Bool
  {
    if (id == null || id.length == 0) return false;
    if (CneModAssets.find('songs/' + id + '/meta.json') != null) return true;
    return Assets.exists(Paths.json(songKey(id, 'meta')), AssetType.TEXT);
  }

  /**
   * 这个 id 是否有 V-Slice 自己的 metadata（有的话优先用 V-Slice）。
   */
  public static function hasVsliceMetadata(id:String):Bool
  {
    // 模组里的歌挂载前缀和内置不同，统一走索引
    return CneModAssets.find('songs/' + id + '/' + id + '-metadata.json') != null;
  }

  public static function hasVsliceChart(id:String):Bool
  {
    return CneModAssets.find('songs/' + id + '/' + id + '-chart.json') != null;
  }

  /**
   * 把 CNE 的 meta.json 翻译成 V-Slice 的 `<id>-metadata.json` 文本（2.2.4）。
   */
  public static function buildMetadataJson(id:String):Null<String>
  {
    if (!funkin.Preferences.cneCompat) return null;

    var meta:Dynamic = readJson(songKey(id, 'meta'));
    if (meta == null) return null;

    var custom:Dynamic = field(meta, 'customValues');
    var diffs:Array<String> = stringArray(field(meta, 'difficulties'));
    if (diffs.length == 0) diffs = ['normal'];

    var firstChart:Dynamic = null;
    for (diff in diffs)
    {
      firstChart = readJson(songKey(id, 'charts/' + diff));
      if (firstChart != null) break;
    }

    var stage:String = 'stage';
    if (firstChart != null)
    {
      var rawStage:Null<String> = str(field(firstChart, 'stage'));
      // 大小写必须原样保留：模组里是 qtStage.xml，转小写后 Android/Linux 上就找不到文件了。
      if (rawStage != null) stage = rawStage;
    }

    var player:String = 'bf';
    var opponent:String = 'dad';
    var girlfriend:String = 'gf';
    if (firstChart != null)
    {
      var lines:Array<Dynamic> = dynamicArray(field(firstChart, 'strumLines'));
      for (line in lines)
      {
        var pos:Null<String> = str(field(line, 'position'));
        var chars:Array<String> = stringArray(field(line, 'characters'));
        if (chars.length == 0) continue;
        var charId:String = chars[0].toLowerCase();
        if (pos == null)
        {
          continue;
        }
        switch (pos.toLowerCase())
        {
          case 'dad' | 'opponent':
            opponent = charId;
          case 'boyfriend' | 'bf':
            player = charId;
          case 'girlfriend' | 'gf':
            girlfriend = charId;
          default:
        }
      }
    }

    var ratings:Dynamic = {};
    var ratingsRaw:Null<String> = custom == null ? null : str(field(custom, 'ratings'));
    if (ratingsRaw != null)
    {
      var body:String = ratingsRaw;
      if (StringTools.startsWith(body, '{')) body = body.substr(1);
      if (StringTools.endsWith(body, '}')) body = body.substr(0, body.length - 1);
      for (piece in body.split(','))
      {
        var pair:Array<String> = piece.split('=>');
        if (pair.length != 2) continue;
        var key:String = StringTools.trim(pair[0]);
        var value:Null<Float> = Std.parseFloat(StringTools.trim(pair[1]));
        if (key.length == 0 || value == null) continue;
        Reflect.setField(ratings, key, value);
      }
    }

    var songName:Null<String> = str(field(meta, 'displayName'));
    if (songName == null) songName = id;

    var bpm:Float = num(field(meta, 'bpm'), 120);
    var noteStyle:Null<String> = custom == null ? null : str(field(custom, 'noteStyle'));
    if (noteStyle == null) noteStyle = 'funkin';
    var artist:Null<String> = custom == null ? null : str(field(custom, 'artist'));
    if (artist == null) artist = 'Unknown';
    var charter:Null<String> = custom == null ? null : str(field(custom, 'charter'));
    if (charter == null) charter = 'Unknown';

    var playData:Dynamic = {
      songVariations: [],
      difficulties: diffs,
      characters: {
        player: player,
        girlfriend: girlfriend,
        opponent: opponent,
        playerVocals: null,
        opponentVocals: null,
        altInstrumentals: null
      },
      stage: stage,
      noteStyle: noteStyle,
      ratings: ratings
    };

    var previewStart:Null<Float> = custom == null ? null : parseNum(field(custom, 'previewStart'));
    if (previewStart != null) Reflect.setField(playData, 'previewStart', previewStart);
    var previewEnd:Null<Float> = custom == null ? null : parseNum(field(custom, 'previewEnd'));
    if (previewEnd != null) Reflect.setField(playData, 'previewEnd', previewEnd);

    var out:Dynamic = {
      version: '2.2.4',
      songName: songName,
      artist: artist,
      charter: charter,
      offsets: {},
      playData: playData,
      generatedBy: 'CNE compat layer',
      timeChanges: CneEvents.buildTimeChanges(id, bpm, Std.int(num(field(meta, 'beatsPerMeasure'), 4)),
        Std.int(num(field(meta, 'stepsPerBeat'), 4)))
    };

    return haxe.Json.stringify(out);
  }

  /**
   * 读模组里那份**原始** CNE 谱面（`songs/<id>/charts/<diff>.json`），不做任何转换。
   * CneEntry.buildChart 优先用它，这样音符类型 / 事件 / 每条 strumLine 的配置都保持原样。
   */
  public static function readOriginalChart(id:String, diff:String):Null<Dynamic>
  {
    if (id == null || id.length == 0) return null;
    if (!hasSong(id)) return null;

    var diffName:String = (diff == null || diff.length == 0) ? 'normal' : diff;
    var chart:Dynamic = readJson(songKey(id, 'charts/' + diffName));
    if (chart == null && diffName != 'normal') chart = readJson(songKey(id, 'charts/normal'));
    if (chart == null)
    {
      // meta 里列了哪些难度就挨个试，谱面文件名和难度 id 不一定一致
      var meta:Dynamic = readJson(songKey(id, 'meta'));
      for (d in stringArray(meta == null ? null : field(meta, 'difficulties')))
      {
        chart = readJson(songKey(id, 'charts/' + d));
        if (chart != null) break;
      }
    }
    return chart;
  }

  /**
   * 把 CNE 的 charts/*.json 合并翻译成 V-Slice 的 `<id>-chart.json` 文本（2.0.0）。
   */
  public static function buildChartJson(id:String):Null<String>
  {
    if (!funkin.Preferences.cneCompat) return null;

    var meta:Dynamic = readJson(songKey(id, 'meta'));
    if (meta == null) return null;

    var diffs:Array<String> = stringArray(field(meta, 'difficulties'));
    if (diffs.length == 0) diffs = ['normal'];

    var notesOut:Dynamic = {};
    var speedOut:Dynamic = {};
    var converted:Int = 0;

    for (diff in diffs)
    {
      var chart:Dynamic = readJson(songKey(id, 'charts/' + diff));
      if (chart == null) continue;

      var speed:Float = num(field(chart, 'scrollSpeed'), 2.0);
      Reflect.setField(speedOut, diff, speed);

      var flat:Array<Dynamic> = [];
      var lines:Array<Dynamic> = dynamicArray(field(chart, 'strumLines'));
      for (i in 0...lines.length)
      {
        var line:Dynamic = lines[i];
        var lane:Int = i;
        var pos:Null<String> = str(field(line, 'position'));
        if (pos != null)
        {
          switch (pos.toLowerCase())
          {
            case 'dad' | 'opponent':
              lane = 1; // V-Slice 里 4-7 是对手侧
            case 'boyfriend' | 'bf':
              lane = 0; // 0-3 是玩家侧，写反了玩家侧就一个音符都没有
            case 'girlfriend' | 'gf':
              lane = 2;
            default:
              lane = i;
          }
        }

        var keyCount:Int = Std.int(num(field(line, 'keyCount'), 4));
        if (keyCount <= 0) keyCount = 4;

        for (note in dynamicArray(field(line, 'notes')))
        {
          var laneIndex:Int = Std.int(num(field(note, 'id'), 0));
          var time:Float = num(field(note, 'time'), 0);
          var length:Float = num(field(note, 'sLen'), 0);

          var entry:Dynamic = {
            t: time,
            d: laneIndex + lane * keyCount
          };
          if (length > 0) Reflect.setField(entry, 'l', length);
          flat.push(entry);
        }
      }

      flat.sort(function(a:Dynamic, b:Dynamic):Int
      {
        var at:Float = num(field(a, 't'), 0);
        var bt:Float = num(field(b, 't'), 0);
        if (at < bt) return -1;
        if (at > bt) return 1;
        return 0;
      });

      Reflect.setField(notesOut, diff, flat);
      converted++;
    }

    if (converted == 0) return null;

    var out:Dynamic = {
      version: '2.0.0',
      scrollSpeed: speedOut,
      events: CneEvents.buildEvents(id),
      notes: notesOut,
      generatedBy: 'CNE compat layer'
    };

    return haxe.Json.stringify(out);
  }

  /**
   * 给「只有 CNE 目录、没有 V-Slice levels」的歌曲合成一个关卡条目，
   * 否则 Freeplay 里根本列不出来（它只遍历 LevelRegistry）。
   */
  public static function buildLevelData(id:String):Null<LevelData>
  {
    if (!funkin.Preferences.cneCompat) return null;

    var meta:Dynamic = readJson(songKey(id, 'meta'));
    if (meta == null) return null;

    var title:Null<String> = str(field(meta, 'displayName'));
    if (title == null) title = id;
    var capsule:String = title.toUpperCase();

    var data:LevelData = {
      version: '1.0.2',
      name: title,
      capsule: {name: capsule, offsets: [0.0, 0.0]},
      titleAsset: 'menuDesat',
      props: [],
      visible: true,
      songs: [id],
      background: '#1b1030'
    };
    return data;
  }

  static function readJson(key:String):Null<Dynamic>
  {
    var text:Null<String> = null;

    // key 可能是真实 asset id（含 assets/ 或 mods/ 前缀），先直接取
    var direct:String = StringTools.endsWith(key, '.json') ? key : key + '.json';
    if (Assets.exists(direct, AssetType.TEXT)) text = Assets.getText(direct);

    if (text == null)
    {
      var path:String = Paths.json(key);
      if (!Assets.exists(path, AssetType.TEXT)) return null;
      text = Assets.getText(path);
    }
    if (text == null) return null;
    try
    {
      return haxe.Json.parse(text);
    }
    catch (e:Dynamic)
    {
      trace('WARN: CNE JSON 解析失败: $key -> $e');
      return null;
    }
  }

  static function field(obj:Dynamic, name:String):Dynamic
  {
    if (obj == null) return null;
    return Reflect.field(obj, name);
  }

  static function str(value:Dynamic):Null<String>
  {
    if (value == null) return null;
    var s:String = Std.string(value);
    return s.length == 0 ? null : s;
  }

  static function num(value:Dynamic, def:Float):Float
  {
    var parsed:Null<Float> = parseNum(value);
    return parsed == null ? def : parsed;
  }

  static function parseNum(value:Dynamic):Null<Float>
  {
    if (value == null) return null;
    var f:Null<Float> = Std.parseFloat(Std.string(value));
    if (f == null || Math.isNaN(f)) return null;
    return f;
  }

  static function stringArray(value:Dynamic):Array<String>
  {
    var result:Array<String> = [];
    if (value == null) return result;
    var arr:Array<Dynamic> = dynamicArray(value);
    for (item in arr)
    {
      var s:Null<String> = str(item);
      if (s != null) result.push(s);
    }
    return result;
  }

  static function dynamicArray(value:Dynamic):Array<Dynamic>
  {
    if (value == null) return [];
    var arr:Array<Dynamic> = cast value;
    return arr == null ? [] : arr;
  }
}