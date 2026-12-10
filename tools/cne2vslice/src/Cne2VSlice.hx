package;

import haxe.Json;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/**
 * CNE (Codename Engine) legacy chart  ->  V-Slice chart data (v2.0.0) + metadata (v2.2.8)
 *
 * 用法:
 *   haxe -cp tools/cne2vslice/src -main Cne2VSlice -- <cneSongDir> <outRoot> [songId]
 *
 * <cneSongDir> 形如 assets/songs/fresh，内含 charts/*.json 与 meta.json
 * 输出 <outRoot>/gameplay/songs/<songId>/<songId>-<difficulty>.json 与 <songId>-metadata.json
 *
 * 纯 haxe 实现，不依赖 flixel / openfl，可直接在 interp 下跑，便于回归测试。
 */
class Cne2VSlice
{
  static inline var CHART_VERSION = "2.0.0";
  static inline var META_VERSION = "2.2.8";
  static inline var STRUMLINE = 4;

  static var warnings:Array<String> = [];
  static var noteTypeMap:Map<Int, String> = [];
  static var unmappedNoteTypes:Map<String, Bool> = new Map();

  static function main():Void
  {
    var args = Sys.args();
    if (args.length < 2)
    {
      Sys.println("usage: haxe -cp <src> -main Cne2VSlice -- <cneSongDir> <outRoot> [songId]");
      Sys.exit(64);
    }

    var songDir = normalize(args[0]);
    var outRoot = normalize(args[1]);
    var songId = args.length > 2 ? args[2] : slugify(Path.withoutDirectory(trimSlash(songDir)));

    if (!FileSystem.exists(songDir + "charts"))
    {
      Sys.println("[error] 找不到 charts 目录: " + songDir + "charts");
      Sys.exit(66);
    }

    var meta:Dynamic = readJson(songDir + "meta.json");
    var chartFiles = FileSystem.readDirectory(songDir + "charts");
    chartFiles.sort(compareDifficulty);

    var outputDir = outRoot + "assets/shared/data/gameplay/songs/" + songId + "/";
    mkdirs(outputDir);

    var difficulties:Array<String> = [];
    var allEvents:Array<Dynamic> = [];
    var seenEvent = new Map<String, Bool>();
    var firstSpeed:Float = 1.0;
    var firstBpm:Float = meta != null && meta.bpm != null ? cast meta.bpm : 0.0;
    var player1:String = "bf";
    var player2:String = "dad";
    var stage:String = "stage";

    for (file in chartFiles)
    {
      if (Path.extension(file).toLowerCase() != "json") continue;

      var diff = Path.withoutExtension(file);
      var raw:Dynamic = readJson(songDir + "charts/" + file);
      if (raw == null)
      {
        warnings.push("跳过无法解析的谱面: " + file);
        continue;
      }

      var song:Dynamic = raw.song != null ? raw.song : raw;

      // CNE 的 noteTypes 是 1 基索引：notes 里的 type=1 对应 noteTypes[0]
      var rawTypes:Array<Dynamic> = song.noteTypes != null ? song.noteTypes : raw.noteTypes;
      buildNoteTypeMap(rawTypes);

      if (song.player1 != null) player1 = cast song.player1;
      if (song.player2 != null) player2 = cast song.player2;
      if (song.stage != null) stage = cast song.stage;
      if (song.bpm != null && firstBpm == 0.0) firstBpm = cast song.bpm;

      var speed:Float = 1.0;
      if (song.speed != null) speed = cast song.speed;
      else if (song.scrollSpeed != null && !Std.isOfType(song.scrollSpeed, String)) speed = cast song.scrollSpeed;
      if (firstSpeed == 1.0) firstSpeed = speed;

      // CNE 原生谱面（codenameChart，strumLines）与 legacy section 谱面并存
      var notes:Array<Dynamic> = song.strumLines != null ? convertStrumLines(song.strumLines, diff) : convertNotes(song.notes, diff);

      // 事件在同曲各难度间通常一致，按 (time, kind, value) 去重
      var events:Array<Dynamic> = convertEvents(song.events);
      for (event in events)
      {
        var key = event.t + "|" + event.e + "|" + Json.stringify(event.v);
        if (seenEvent.exists(key)) continue;
        seenEvent.set(key, true);
        allEvents.push(event);
      }

      var chart:Dynamic = {
        version: CHART_VERSION,
        scrollSpeed: {"default": speed},
        events: events,
        notes: {},
        generatedBy: generatedBy()
      };
      Reflect.setField(chart.notes, diff, notes);

      writeJson(outputDir + songId + "-" + diff + ".json", chart);
      difficulties.push(diff);

      Sys.println("[chart] " + diff + ": " + notes.length + " notes, " + events.length + " events, speed " + speed);
    }

    if (difficulties.length == 0)
    {
      Sys.println("[error] 没有生成任何谱面");
      Sys.exit(65);
    }

    var displayName:String = meta != null && meta.displayName != null ? cast meta.displayName : songId;
    var ratings = {};
    for (diff in difficulties)
      Reflect.setField(ratings, diff, 0);

    var metadata:Dynamic = {
      version: META_VERSION,
      songName: displayName,
      artist: "Unknown",
      charter: "Converted from CNE",
      timeFormat: "ms",
      timeChanges: [
        {
          t: 0,
          bpm: firstBpm <= 0 ? 100.0 : firstBpm,
          n: 4,
          d: 4,
          bt: 0
        }
      ],
      playData: {
        difficulties: difficulties,
        characters: {
          player: player1,
          girlfriend: "gf",
          opponent: player2
        },
        stage: stage,
        noteStyle: "funkin",
        ratings: ratings
      },
      generatedBy: generatedBy()
    };

    writeJson(outputDir + songId + "-metadata.json", metadata);

    // 未识别的 CNE 音符类型不丢，落成 sidecar 供运行期绑定
    if (unmappedNoteTypes.keys().hasNext())
    {
      var unmapped:Array<String> = [];
      for (key in unmappedNoteTypes.keys()) unmapped.push(key);
      writeJson(outputDir + songId + "-cne-notetypes.json", {
        source: "CNE noteTypes",
        unmapped: unmapped,
        mapped: {noanim: "No Anim Note"}
      });
      warnings.push("[" + songId + "] 未映射的音符类型: " + unmapped.join(", "));
    }

    Sys.println("[meta] " + songId + " -> " + outputDir + "  difficulties=" + difficulties.join(","));
    if (warnings.length > 0)
    {
      Sys.println("[warn] " + warnings.length + " 条:");
      for (w in warnings) Sys.println("   - " + w);
    }
  }

  /**
   * CNE legacy section -> V-Slice 扁平 notes。
   *
   * CNE 语义 (见 FNFLegacyParser):
   *   data = note[1] % 8 ; type = floor(note[1] / 8)
   *   gottaHit = data >= 4 ? !mustHitSection : mustHitSection
   * V-Slice 语义: 0..3 = player, 4..7 = opponent。
   */
  static function convertNotes(sections:Array<Dynamic>, diff:String):Array<Dynamic>
  {
    var out:Array<Dynamic> = [];
    if (sections == null) return out;

    var dropped = 0;

    for (section in sections)
    {
      if (section == null) continue;
      var mustHit:Bool = section.mustHitSection == true;
      var rows:Array<Dynamic> = section.sectionNotes;
      if (rows == null) continue;

      for (row in rows)
      {
        if (row == null || row.length < 2) continue;

        var rawData:Int = Std.int(cast(row[1], Float));
        if (rawData < 0)
        {
          dropped++;
          continue;
        }

        var data = rawData % 8;
        var kindIndex = Std.int(rawData / 8);
        var toPlayer = (data >= 4) ? !mustHit : mustHit;

        var vsliceData = toPlayer ? (data % STRUMLINE) : (data % STRUMLINE) + STRUMLINE;

        var third:Dynamic = row.length > 3 ? row[3] : null;
        var kindName:String = Std.isOfType(third, String) ? cast third : null;
        var typeIndex:Int = (Std.isOfType(third, Int) && cast(third, Int) > 0) ? cast(third, Int) : kindIndex;
        var kind:Null<String> = resolveKind(typeIndex, kindName);

        out.push({
          t: toFloat(row[0]),
          d: vsliceData,
          l: row.length > 2 ? toFloat(row[2]) : 0.0,
          k: kind
        });
      }
    }

    if (dropped > 0) warnings.push("[" + diff + "] 丢弃 " + dropped + " 个 data<0 的无效音符");
    return sortNotes(out);
  }

  /**
   * CNE 原生谱面：strumLines[].type（0 = 对手，1 = 玩家），
   * notes: {id: 0..3, time: ms, sLen: ms, type: 乐器/样式索引}
   * 转换到 V-Slice 的 0..3（玩家）/ 4..7（对手）。
   */
  static function convertStrumLines(strumLines:Array<Dynamic>, diff:String):Array<Dynamic>
  {
    var out:Array<Dynamic> = [];
    if (strumLines == null) return out;

    var skippedLines = 0;

    for (line in strumLines)
    {
      if (line == null) continue;
      var lineType:Int = line.type != null ? Std.int(cast(line.type, Float)) : 1;
      if (lineType != 0 && lineType != 1)
      {
        skippedLines++; // 例如 gf 的装饰轨，V-Slice 没有对应物
        continue;
      }

      var keyCount:Int = line.keyCount != null ? Std.int(cast(line.keyCount, Float)) : 4;
      var notes:Array<Dynamic> = line.notes;
      if (notes == null) continue;

      for (note in notes)
      {
        if (note == null) continue;
        var id:Int = note.id != null ? Std.int(cast(note.id, Float)) : 0;
        if (id < 0 || id >= keyCount) continue;

        var base = lineType == 1 ? 0 : 4;
        var typeIndex:Int = note.type != null ? Std.int(cast(note.type, Float)) : 0;

        out.push({
          t: toFloat(note.time),
          d: base + (id % STRUMLINE),
          l: note.sLen != null ? toFloat(note.sLen) : 0.0,
          k: resolveKind(typeIndex, null)
        });
      }
    }

    if (skippedLines > 0) warnings.push("[" + diff + "] 跳过 " + skippedLines + " 条非玩家/对手轨（如 gf 轨）");
    return sortNotes(out);
  }

  /**
   * CNE: {time, name, params:[...]} -> V-Slice: {t, e, v:{value1..n}}
   * 未识别的 CNE 事件不丢弃，交给 funkin.cne.CneLegacyEvents 在运行时解释。
   */
  static function convertEvents(events:Array<Dynamic>):Array<Dynamic>
  {
    var out:Array<Dynamic> = [];
    if (events == null) return out;

    for (event in events)
    {
      if (event == null) continue;
      var value:Dynamic = {};
      var params:Array<Dynamic> = event.params;
      if (params != null)
      {
        for (i in 0...params.length)
          Reflect.setField(value, "value" + (i + 1), params[i]);
      }

      out.push({
        t: toFloat(event.time),
        e: event.name,
        v: value
      });
    }
    return out;
  }

  /**
   * V-Slice 侧按时间顺序消费音符，稳定排序避免同帧音符错位。
   */
  static function sortNotes(notes:Array<Dynamic>):Array<Dynamic>
  {
    notes.sort(function(a:Dynamic, b:Dynamic)
    {
      if (a.t == b.t) return Std.int(cast(a.d, Float) - cast(b.d, Float));
      return a.t < b.t ? -1 : 1;
    });
    return notes;
  }

  /**
   * CNE noteTypes 是 1 基索引；V-Slice 的 NoteKind 用字符串 id。
   * 已知内置：`noanim`（对应 CNE 的 "No Anim Note"）。
   */
  static function buildNoteTypeMap(types:Array<Dynamic>):Void
  {
    if (types == null) return;
    noteTypeMap = new Map<Int, String>();
    for (i in 0...types.length)
      noteTypeMap.set(i + 1, mapTypeName(Std.string(types[i])));
  }

  static function mapTypeName(name:String):Null<String>
  {
    var key = StringTools.trim(name).toLowerCase();
    switch (key)
    {
      case "no anim note" | "noanim" | "no-anim":
        return "noanim";
      default:
        if (key != "") unmappedNoteTypes.set(name, true);
        return null;
    }
  }

  static function resolveKind(typeIndex:Int, typeName:String):Null<String>
  {
    if (typeName != null && StringTools.trim(typeName) != "") return mapTypeName(typeName);
    if (typeIndex <= 0) return null;
    return noteTypeMap.exists(typeIndex) ? noteTypeMap.get(typeIndex) : null;
  }

  static function generatedBy():String
  {
    return "cne2vslice (CNE -> V-Slice bridge)";
  }

  static function compareDifficulty(a:String, b:String):Int
  {
    var order = ["easy", "normal", "hard", "erect", "nightmare"];
    var ia = order.indexOf(Path.withoutExtension(a));
    var ib = order.indexOf(Path.withoutExtension(b));
    if (ia < 0) ia = 99;
    if (ib < 0) ib = 99;
    return ia == ib ? 0 : (ia < ib ? -1 : 1);
  }

  static function toFloat(value:Dynamic):Float
  {
    if (value == null) return 0.0;
    if (Std.isOfType(value, String)) return Std.parseFloat(cast value);
    return cast(value, Float);
  }

  /**
   * CNE 里存在带空格的 id（"philly nice"），V-Slice 的注册表 id 走路径，空格容易出问题，
   * 统一压成 kebab-case，并保证同名 id 稳定。
   */
  static function slugify(name:String):String
  {
    var out = new StringBuf();
    var lastDash = false;
    for (i in 0...name.length)
    {
      var ch = name.charAt(i).toLowerCase();
      var code = name.charCodeAt(i);
      var isAlnum = (code >= 97 && code <= 122) || (code >= 48 && code <= 57);
      if (isAlnum)
      {
        out.add(ch);
        lastDash = false;
      }
      else if (!lastDash && out.length > 0)
      {
        out.add("-");
        lastDash = true;
      }
    }
    var result = out.toString();
    while (result.length > 0 && result.charAt(result.length - 1) == "-")
      result = result.substr(0, result.length - 1);
    return result == "" ? name : result;
  }

  static function trimSlash(path:String):String
  {
    var result = path;
    while (result.length > 1 && result.charAt(result.length - 1) == "/")
      result = result.substr(0, result.length - 1);
    return result;
  }

  static function normalize(path:String):String
  {
    if (path.length > 0 && path.charAt(path.length - 1) != "/") path += "/";
    return path;
  }

  static function mkdirs(path:String):Void
  {
    var parts = path.split("/");
    var current = path.charAt(0) == "/" ? "/" : "";
    for (part in parts)
    {
      if (part == "") continue;
      current += part + "/";
      if (!FileSystem.exists(current)) FileSystem.createDirectory(current);
    }
  }

  static function readJson(path:String):Dynamic
  {
    if (!FileSystem.exists(path)) return null;
    try
      return Json.parse(File.getContent(path))
    catch (e:Dynamic)
    {
      warnings.push("JSON 解析失败 " + path + ": " + Std.string(e));
      return null;
    }
  }

  static function writeJson(path:String, data:Dynamic):Void
  {
    File.saveContent(path, Json.stringify(data, "\t"));
  }
}