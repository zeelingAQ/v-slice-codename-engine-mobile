package;

import haxe.Json;
import haxe.io.Path;
import haxe.xml.Access;
import sys.FileSystem;
import sys.io.File;

/**
 * CNE 角色 XML  ->  V-Slice CharacterData (1.0.2)
 *
 * 用法:
 *   haxe -cp tools/cne2vslice/src -main CneChar2VSlice -- <character.xml> <outRoot> [characterId]
 *
 * 映射要点：
 *   character@sprite        -> assetPath（贴图/图集，落在 gameplay/characters/<id>/）
 *   character@x/y           -> offsets（V-Slice 里角色偏移就叫 offsets）
 *   character@camx/camy     -> cameraOffsets（缺省沿用 V-Slice 的 [0, 25] 语义时要显式给 0）
 *   character@icon          -> healthIcon.id
 *   character@flipX         -> flipX
 *   character@antialiasing  -> isPixel（false 视为像素角色，近似处理，记进 cne）
 *   character@holdTime      -> singTime
 *   anim@x/y                -> animations[].offsets
 *   anim@indices            -> animations[].frameIndices（支持 0..14 与逗号混写）
 */
class CneChar2VSlice
{
  static inline var CHAR_VERSION = "1.0.2";

  static var warnings:Array<String> = [];

  static function main():Void
  {
    var args = Sys.args();
    if (args.length < 2)
    {
      Sys.println("usage: haxe -cp <src> -main CneChar2VSlice -- <character.xml> <outRoot> [characterId]");
      Sys.exit(64);
    }

    var xmlPath = args[0];
    var outRoot = args[1];
    if (outRoot.length > 0 && outRoot.charAt(outRoot.length - 1) != "/") outRoot += "/";
    var charId = args.length > 2 ? args[2] : Path.withoutExtension(Path.withoutDirectory(xmlPath));
    var imgRoot = args.length > 3 ? args[3] : Path.directory(xmlPath).split("/data/characters")[0] + "/images/characters";

    if (!FileSystem.exists(xmlPath))
    {
      Sys.println("[error] XML 不存在: " + xmlPath);
      Sys.exit(66);
    }

    var text = File.getContent(xmlPath);
    var declared = text.indexOf("codename-engine-character") >= 0;

    var root:Access = null;
    try
    {
      root = new Access(Xml.parse(text).firstElement());
    }
    catch (e:Dynamic)
    {
      Sys.println("[error] XML 解析失败: " + Std.string(e));
      Sys.exit(65);
    }

    if (root == null)
    {
      Sys.println("[error] XML 根节点缺失");
      Sys.exit(65);
    }

    var sprite = root.has.sprite ? root.att.sprite : charId;
    var anims:Array<Dynamic> = [];

    for (node in root.elements)
    {
      if (node.name != "anim") continue;
      var animName = node.has.name ? node.att.name : null;
      if (animName == null) continue;

      anims.push({
        name: animName,
        prefix: node.has.anim ? node.att.anim : animName,
        offsets: [attrFloat(node, "x", 0), attrFloat(node, "y", 0)],
        looped: node.has.loop ? node.att.loop == "true" : false,
        frameRate: node.has.fps ? Std.parseInt(node.att.fps) : 24,
        frameIndices: node.has.indices ? parseIndices(node.att.indices) : null,
        animType: "framelabel"
      });
    }

    if (anims.length == 0) warnings.push("没有任何 <anim> 节点，V-Slice 侧会退化到单帧");

    var isPixel = root.has.antialiasing && root.att.antialiasing == "false";

    // CNE 允许 sprite 指向一个目录（Adobe Animate 图集），V-Slice 对应 animateatlas
    var atlasDir = imgRoot + "/" + sprite;
    var isAtlas = FileSystem.exists(atlasDir) && FileSystem.isDirectory(atlasDir) && FileSystem.exists(atlasDir + "/Animation.json");

    var data:Dynamic = {
      version: CHAR_VERSION,
      name: charId,
      assetPath: sprite,
      renderType: isAtlas ? "animateatlas" : "sparrow",
      scale: attrFloat(root, "scale", 1),
      healthIcon: {id: root.has.icon ? root.att.icon : charId},
      offsets: [attrFloat(root, "x", 0), attrFloat(root, "y", 0)],
      cameraOffsets: [attrFloat(root, "camx", 0), attrFloat(root, "camy", 0)],
      isPixel: isPixel,
      danceEvery: 1.0,
      singTime: attrFloat(root, "holdTime", 4.0),
      animations: anims,
      startingAnimation: "idle",
      flipX: root.has.flipX ? root.att.flipX == "true" : false,
      applyStageMatrix: false,
      cne: {
        source: xmlPath,
        declared: declared,
        isPlayer: root.has.isPlayer ? root.att.isPlayer == "true" : false,
        color: root.has.color ? root.att.color : "#FFFFFF",
        centerCam: root.has.centercam ? root.att.centercam == "true" : false,
        gameOverChar: root.has.gameOverChar ? root.att.gameOverChar : "",
        sprite: sprite,
        animCount: anims.length
      }
    };

    var outDir = outRoot + "assets/shared/data/gameplay/characters/";
    mkdirs(outDir);
    File.saveContent(outDir + charId + ".json", Json.stringify(data, "\t"));

    Sys.println("[char] " + charId + " -> " + outDir + charId + ".json  anims=" + anims.length + " sprite=" + sprite
      + (declared ? "" : " (未声明 CNE)"));
    for (w in warnings) Sys.println("[warn] " + w);
  }

  /**
   * CNE 的 indices 支持 "0..14"、"0,1,2" 和 "0..3,8" 混写。
   */
  static function parseIndices(raw:String):Array<Int>
  {
    var result:Array<Int> = [];
    for (chunk in raw.split(","))
    {
      var part = StringTools.trim(chunk);
      if (part == "") continue;

      var rangeAt = part.indexOf("..");
      if (rangeAt > 0)
      {
        var from = Std.parseInt(StringTools.trim(part.substr(0, rangeAt)));
        var to = Std.parseInt(StringTools.trim(part.substr(rangeAt + 2)));
        if (from == null || to == null) continue;
        if (to >= from && to - from < 4096)
        {
          for (i in from...to + 1) result.push(i);
        }
        else
        {
          for (i in to...from + 1) result.push(i);
        }
      }
      else
      {
        var value = Std.parseInt(part);
        if (value != null) result.push(value);
      }
    }
    return result;
  }

  static function attrFloat(node:Access, name:String, fallback:Float):Float
  {
    if (!node.has.resolve(name)) return fallback;
    var value = Std.parseFloat(node.att.resolve(name));
    return Math.isNaN(value) ? fallback : value;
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
}