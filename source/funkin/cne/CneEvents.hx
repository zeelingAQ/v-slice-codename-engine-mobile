package funkin.cne;

import funkin.Paths;
import openfl.utils.AssetType;
import openfl.utils.Assets;

/**
 * 把 CNE 的 `data/cne/songs/<id>/events.json` 翻译成 V-Slice 的 `events[]`。
 *
 * CNE 的事件是「名字 + 位置参数数组」（`{name, time, params}`），V-Slice 的是
 * 「名字 + 具名对象」（`{t, e, v}`）。两边语义高度重合，所以这里逐条换名换形，
 * 不新造一套事件播放器——`SongEventRegistry` 会照常按 `e` 找到处理器。
 *
 * 参数下标一律按 `EventsData.hx` 的 `defaultEventsParams` 声明顺序取，
 * CNE 保存时会把尾部默认值裁掉，所以短数组要按下标兜默认值。
 *
 * 映射表：
 *
 *   Camera Zoom            -> ZoomCamera   {zoom, duration, ease, easeDir, mode}
 *   Camera Movement        -> FocusCamera  {char, x, y, duration, ease, easeDir}
 *   Camera Position        -> FocusCamera  {char, x, y, ...}
 *   Camera Modulo Change   -> SetCameraBop {intensity, offset, rate}
 *   Scroll Speed Change    -> ScrollSpeed  {scroll, duration, ease, easeDir, absolute}
 *   Play Animation         -> PlayAnimation{target, anim, force}
 *   BPM Change             -> 不进事件表，改写 metadata 的 timeChanges
 *
 * 明确不转（V-Slice 没有对应概念，丢弃并计数）：
 *   Add Camera Zoom / Camera Flash / Camera Bop / Character Change /
 *   Alt Animation Toggle / Time Signature Change / HScript Call
 */
class CneEvents
{
  public static inline var ROOT:String = 'cne/songs/';

  // 事件文件双路径：cne/songs/<id>/events 优先，其次 CNE 原生的 songs/<id>/events
  static function eventsKey(songId:String):String
  {
    for (dir in ['cne/songs/', 'songs/'])
    {
      var key:String = dir + songId + '/events';
      if (Assets.exists(Paths.json(key), AssetType.TEXT)) return key;
    }
    return ROOT + songId + '/events';
  }

  /**
   * 读取一首 CNE 歌的事件并翻译，返回 V-Slice 的 `events` 数组（已按时间升序）。
   * 没有 events.json 就返回空数组。
   */
  public static function buildEvents(songId:String):Array<Dynamic>
  {
    var data:Null<Dynamic> = readJson(eventsKey(songId));
    if (data == null) return [];
    return convert(dynamicArray(field(data, 'events')));
  }

  /**
   * 从任意 key 读事件（`events.json` 或变体 `events-<id>.json` 都能用）。
   */
  public static function buildEventsFromKey(key:String):Array<Dynamic>
  {
    var data:Null<Dynamic> = readJson(key);
    if (data == null) return [];
    return convert(dynamicArray(field(data, 'events')));
  }

  /**
   * CNE 的 BPM Change 事件在 V-Slice 里不是事件而是 `timeChanges` 段落。
   * 把 `BPM Change` 按时间顺序折成 `{t, b, bpm, n, d, bt}`，`b` 是累计拍数。
   */
  public static function buildTimeChanges(songId:String, defaultBpm:Float, beatsPerMeasure:Int = 4, stepsPerBeat:Int = 4):Array<Dynamic>
  {
    var bt:Array<Int> = [];
    var steps:Int = stepsPerBeat <= 0 ? 4 : stepsPerBeat;
    for (_ in 0...4) bt.push(steps);

    var result:Array<Dynamic> = [
      {
        t: 0,
        b: 0,
        bpm: defaultBpm,
        n: beatsPerMeasure <= 0 ? 4 : beatsPerMeasure,
        d: 4,
        bt: bt
      }
    ];

    var data:Null<Dynamic> = readJson(eventsKey(songId));
    if (data == null) return result;

    var curBpm:Float = defaultBpm;
    var curT:Float = 0;
    var curB:Float = 0;

    for (e in dynamicArray(field(data, 'events')))
    {
      if (str(field(e, 'name')) != 'BPM Change') continue;
      var p:Array<Dynamic> = dynamicArray(field(e, 'params'));
      var target:Null<Float> = parseNum(p.length > 0 ? p[0] : null);
      if (target == null || target <= 0) continue;
      var time:Float = num(field(e, 'time'), 0);
      if (time <= curT) continue;
      if (Math.abs(target - curBpm) < 0.0001) continue;

      curB += (time - curT) / (60000 / curBpm);
      curT = time;
      curBpm = target;

      result.push({
        t: curT,
        b: curB,
        bpm: curBpm,
        n: beatsPerMeasure <= 0 ? 4 : beatsPerMeasure,
        d: 4,
        bt: bt
      });
    }

    return result;
  }

  static function convert(raw:Array<Dynamic>):Array<Dynamic>
  {
    var out:Array<Dynamic> = [];
    var skipped:Map<String, Int> = new Map<String, Int>();
    var lastChar:Int = 1; // CNE 开局镜头对着 opponent，对不上就退回 dad
    var scrollFactor:Float = 1.0;

    for (e in raw)
    {
      var name:Null<String> = str(field(e, 'name'));
      if (name == null) continue;

      var time:Float = num(field(e, 'time'), 0);
      var p:Array<Dynamic> = dynamicArray(field(e, 'params'));

      switch (name)
      {
        case 'Camera Zoom':
          // [0]Tween? [1]NewZoom [2]camGame/camHUD [3]Steps [4]Ease [5]EaseDir [6]direct/stage [7]Multiplicative?
          if (pStr(p, 2, 'camGame') == 'camHUD')
          {
            skip(skipped, 'Camera Zoom (camHUD)');
            continue;
          }
          var tween:Bool = pBool(p, 0, true);
          out.push({
            t: time,
            e: 'ZoomCamera',
            v: {
              zoom: pNum(p, 1, 1),
              duration: tween ? pNum(p, 3, 4) : 0,
              ease: tween ? easeName(pStr(p, 4, 'linear')) : 'INSTANT',
              easeDir: easeDir(pStr(p, 5, 'In')),
              mode: pStr(p, 6, 'direct'),
              widescreenScaleX: 0,
              widescreenScaleY: 0
            }
          });

        case 'Camera Movement':
          // [0]StrumLine [1]Tween? [2]Steps [3]Ease [4]EaseDir [5]OffX [6]OffY
          var strum:Int = Std.int(pNum(p, 0, 0));
          lastChar = charOfStrumLine(strum);
          var moveTween:Bool = pBool(p, 1, true);
          var moveEase:Null<String> = pStr(p, 3, 'CLASSIC');
          out.push({
            t: time,
            e: 'FocusCamera',
            v: {
              char: lastChar,
              x: pNum(p, 5, 0),
              y: pNum(p, 6, 0),
              duration: moveTween ? pNum(p, 2, 4) : 0,
              ease: (moveTween && moveEase != 'CLASSIC') ? easeName(moveEase) : 'INSTANT',
              easeDir: easeDir(pStr(p, 4, 'In'))
            }
          });

        case 'Camera Position':
          // [0]X [1]Y [2]Tween? [3]Steps [4]Ease [5]EaseDir [6]IsOffset?
          var isOffset:Bool = pBool(p, 6, false);
          var posTween:Bool = pBool(p, 2, true);
          var posEase:Null<String> = pStr(p, 4, 'CLASSIC');
          out.push({
            t: time,
            e: 'FocusCamera',
            v: {
              // IsOffset 是「在当前落点上再挪一点」，当前落点就是上一次 Camera Movement 的目标
              char: isOffset ? lastChar : -1,
              x: pNum(p, 0, 0),
              y: pNum(p, 1, 0),
              duration: posTween ? pNum(p, 3, 4) : 0,
              ease: (posTween && posEase != 'CLASSIC') ? easeName(posEase) : 'INSTANT',
              easeDir: easeDir(pStr(p, 5, 'In'))
            }
          });

        case 'Camera Modulo Change':
          // [0]Interval [1]BumpStrength [2]BEAT/MEASURE/STEP [3]BeatOffset
          var interval:Float = pNum(p, 0, 4);
          var every:Null<String> = pStr(p, 2, 'BEAT');
          var rate:Float = switch (every == null ? 'BEAT' : every.toUpperCase())
          {
            case 'MEASURE': interval * 4;
            case 'STEP': interval * 0.25;
            default: interval;
          }
          out.push({
            t: time,
            e: 'SetCameraBop',
            v: {
              intensity: pNum(p, 1, 1),
              offset: pNum(p, 3, 0),
              rate: rate
            }
          });

        case 'Scroll Speed Change':
          // [0]Tween? [1]NewSpeed [2]Steps [3]Ease [4]EaseDir [5]Multiplicative?
          var scrollSpeed:Float = pNum(p, 1, 1);
          var scrollTween:Bool = pBool(p, 0, true);
          var multiplicative:Bool = pBool(p, 5, false);
          var target:Float;
          var absolute:Bool;
          if (multiplicative)
          {
            scrollFactor *= scrollSpeed;
            target = scrollFactor;
            absolute = false;
          }
          else
          {
            scrollFactor = 1.0;
            target = scrollSpeed;
            absolute = true;
          }
          out.push({
            t: time,
            e: 'ScrollSpeed',
            v: {
              scroll: target,
              duration: scrollTween ? pNum(p, 2, 4) : 0,
              ease: scrollTween ? easeName(pStr(p, 3, 'linear')) : 'INSTANT',
              easeDir: easeDir(pStr(p, 4, 'In')),
              absolute: absolute,
              strumline: 'both'
            }
          });

        case 'Play Animation':
          // [0]StrumLine [1]Animation [2]IsForced? [3]Context
          out.push({
            t: time,
            e: 'PlayAnimation',
            v: {
              target: targetNameOfStrumLine(Std.int(pNum(p, 0, 0))),
              anim: pStr(p, 1, 'idle'),
              force: pBool(p, 2, false)
            }
          });

        case 'BPM Change':
          // 不产生事件：折进 metadata 的 timeChanges，见 buildTimeChanges()
          skip(skipped, 'BPM Change (-> timeChanges)');

        default:
          skip(skipped, name);
      }
    }

    out.sort(function(a:Dynamic, b:Dynamic):Int
    {
      var at:Float = num(field(a, 't'), 0);
      var bt:Float = num(field(b, 't'), 0);
      if (at < bt) return -1;
      if (at > bt) return 1;
      return 0;
    });

    if (skipped.keys().hasNext())
    {
      var parts:Array<String> = [];
      for (k in skipped.keys())
        parts.push('$k x${skipped.get(k)}');
      trace('[CNE] 未映射事件: ' + parts.join(', '));
    }

    return out;
  }

  /**
   * CNE 的 strumLine 序号 -> V-Slice FocusCamera 的 char。
   * CNE: 0 = dad/opponent，1 = boyfriend，2 = girlfriend；V-Slice: 1 = dad，0 = bf，2 = gf。
   */
  static function charOfStrumLine(strum:Int):Int
  {
    return switch (strum)
    {
      case 0: 1;
      case 1: 0;
      case 2: 2;
      default: 1;
    }
  }

  static function targetNameOfStrumLine(strum:Int):String
  {
    return switch (strum)
    {
      case 0: 'dad';
      case 1: 'bf';
      case 2: 'gf';
      default: 'dad';
    }
  }

  static function easeName(ease:Null<String>):String
  {
    if (ease == null) return 'linear';
    if (ease == 'CLASSIC') return 'INSTANT';
    return ease;
  }

  static function easeDir(dir:Null<String>):String
  {
    if (dir == null) return 'In';
    return switch (dir.toLowerCase())
    {
      case 'in': 'In';
      case 'out': 'Out';
      case 'inout': 'InOut';
      default: 'In';
    }
  }

  static function skip(map:Map<String, Int>, name:String):Void
  {
    map.set(name, (map.exists(name) ? map.get(name) : 0) + 1);
  }

  static function pRaw(p:Array<Dynamic>, i:Int):Dynamic
  {
    if (p == null || i < 0 || i >= p.length) return null;
    return p[i];
  }

  static function pNum(p:Array<Dynamic>, i:Int, def:Float):Float
  {
    var v:Null<Float> = parseNum(pRaw(p, i));
    return v == null ? def : v;
  }

  static function pBool(p:Array<Dynamic>, i:Int, def:Bool):Bool
  {
    var v:Dynamic = pRaw(p, i);
    if (v == null) return def;
    if (Std.isOfType(v, Bool)) return cast v;
    var s:String = Std.string(v).toLowerCase();
    if (s == 'true') return true;
    if (s == 'false') return false;
    return def;
  }

  static function pStr(p:Array<Dynamic>, i:Int, def:String):String
  {
    var v:Dynamic = pRaw(p, i);
    if (v == null) return def;
    var s:String = Std.string(v);
    return s.length == 0 ? def : s;
  }

  static function readJson(key:String):Null<Dynamic>
  {
    var path:String = Paths.json(key);
    if (!Assets.exists(path, AssetType.TEXT)) return null;
    var text:Null<String> = Assets.getText(path);
    if (text == null) return null;
    try
    {
      return haxe.Json.parse(text);
    }
    catch (e:Dynamic)
    {
      trace('WARN: CNE 事件 JSON 解析失败: $key -> $e');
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

  static function dynamicArray(value:Dynamic):Array<Dynamic>
  {
    if (value == null) return [];
    var arr:Array<Dynamic> = cast value;
    return arr == null ? [] : arr;
  }
}