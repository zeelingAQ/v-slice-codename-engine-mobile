package;

import haxe.Json;
import haxe.io.Path;
import haxe.xml.Access;
import sys.FileSystem;
import sys.io.File;

/**
 * CNE 舞台 XML  ->  V-Slice StageData (v1.0.2)，把 CNE 独有的数值带过来。
 *
 * 用法:
 *   haxe -cp tools/cne2vslice/src -main CneStage2VSlice -- <stage.xml> <outRoot> [stageId]
 *
 * 坐标基准（偏差）规则：
 *   - XML 头（DOCTYPE 或根节点属性）声明了 codename/cne  -> positionBasis = "cne"
 *     角色 position 按 CNE 原值输出，运行时由 CneStageBinder 加上 characterOrigin；
 *     精灵 x/y 两边语义一致，直接落地。
 *   - 未声明 -> positionBasis = "vslice"，角色位置取 V-Slice 默认值，不做 CNE 偏移换算，
 *     精灵仍按原坐标写入（与 V-Slice 的 prop.x/y 语义相同）。
 */
class CneStage2VSlice
{
  static inline var STAGE_VERSION = "1.0.2";

  // CNE 的默认角色坐标（见 CNE Stage.getDefaultPos）
  static inline var CNE_DEFAULT_BF_X = 770.0;
  static inline var CNE_DEFAULT_BF_Y = 100.0;
  static inline var CNE_DEFAULT_DAD_X = 100.0;
  static inline var CNE_DEFAULT_DAD_Y = 100.0;
  static inline var CNE_DEFAULT_GF_X = 400.0;
  static inline var CNE_DEFAULT_GF_Y = 130.0;

  static var warnings:Array<String> = [];
  static var copyPlan:Array<String> = [];

  static function main():Void
  {
    var args = Sys.args();
    if (args.length < 2)
    {
      Sys.println("usage: haxe -cp <src> -main CneStage2VSlice -- <stage.xml> <outRoot> [stageId]");
      Sys.exit(64);
    }

    var xmlPath = args[0];
    var outRoot = args[1];
    if (outRoot.length > 0 && outRoot.charAt(outRoot.length - 1) != "/") outRoot += "/";
    var stageId = args.length > 2 ? args[2] : Path.withoutExtension(Path.withoutDirectory(xmlPath));

    if (!FileSystem.exists(xmlPath))
    {
      Sys.println("[error] XML 不存在: " + xmlPath);
      Sys.exit(66);
    }

    var text = File.getContent(xmlPath);
    var isCne = declaresCne(text);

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

    var folder = root.has.folder ? root.att.folder : "";
    if (folder != "" && !StringTools.endsWith(folder, "/")) folder += "/";

    var props:Array<Dynamic> = [];
    var characters:Dynamic = {
      bf: makeChar(isCne ? "bf" : "bf", "bf", isCne),
      dad: makeChar(isCne ? "dad" : "dad", "dad", isCne),
      gf: makeChar(isCne ? "gf" : "gf", "gf", isCne)
    };

    var charSeen = new Map<String, Bool>();
    var zIndex = 0;
    collect(root, "", isCne, folder, props, characters, charSeen, function() return zIndex++, warnings);

    // 未在 XML 出现的角色保持默认值
    for (key in ["bf", "dad", "gf"])
      if (!charSeen.exists(key)) Reflect.setField(characters, key, makeChar(key, key, isCne));

    var stage:Dynamic = {
      version: STAGE_VERSION,
      name: root.has.name ? root.att.name : stageId,
      props: props,
      characters: characters,
      cameraZoom: root.has.zoom ? parseFloat(root.att.zoom, 1.0) : 1.0,
      cne: {
        positionBasis: isCne ? "cne" : "vslice",
        source: xmlPath,
        assetFolder: folder,
        cameraStart: [
          root.has.startCamPosX ? parseFloat(root.att.startCamPosX, 0) : 0,
          root.has.startCamPosY ? parseFloat(root.att.startCamPosY, 0) : 0
        ],
        declaredCne: isCne,
        // 角色锚点差异：CNE 写左上角，V-Slice 的 position 是脚下锚点
        characterAnchor: isCne ? "topleft" : "feet",
        offsetNote: isCne
          ? "按 CNE 偏差：运行时 position = raw + characterOrigin"
          : "按 V-Slice 偏差：position 直接作为 feet 锚点"
      }
    };

    var outDir = outRoot + "assets/shared/data/gameplay/stages/";
    mkdirs(outDir);
    File.saveContent(outDir + stageId + ".json", Json.stringify(stage, "\t"));
    File.saveContent(outDir + stageId + "-copy-plan.txt", copyPlan.join("\n") + "\n");

    Sys.println("[stage] " + stageId + " -> " + outDir + stageId + ".json");
    Sys.println("        basis=" + (isCne ? "cne" : "vslice") + " props=" + props.length + " zoom=" + stage.cameraZoom);
    if (copyPlan.length > 0) Sys.println("        资源拷贝 " + copyPlan.length + " 条，见 " + stageId + "-copy-plan.txt");
    for (w in warnings) Sys.println("[warn] " + w);
  }

  static function declaresCne(text:String):Bool
  {
    var head = text.substr(0, Std.int(Math.min(text.length, 400))).toLowerCase();
    if (head.indexOf("codename-engine-stage") >= 0) return true;
    if (head.indexOf("codename") >= 0) return true;
    // 根节点属性写法: <stage engine="cne"> 或 <stage cne="true">
    var match = ~/<stage[^>]*(engine|cne)\s*=\s*"([^"]*)"/i;
    if (match.match(text))
    {
      var value = match.matched(2).toLowerCase();
      return value == "cne" || value == "true" || value == "codename";
    }
    return false;
  }

  static function collect(root:Access, memoryTier:String, isCne:Bool, folder:String, props:Array<Dynamic>, characters:Dynamic,
      charSeen:Map<String, Bool>, nextZ:Void->Int, warnings:Array<String>):Void
  {
    for (node in root.elements)
    {
      switch (node.name)
      {
        case "high-memory", "low-memory":
          var tier = if (node.name == "high-memory") "high" else "low";
          collect(node, tier, isCne, folder, props, characters, charSeen, nextZ, warnings);

        case "sprite", "spr", "sparrow":
          if (!node.has.name || !node.has.sprite)
          {
            warnings.push("跳过缺少 name/sprite 的节点");
            continue;
          }
          props.push(makeProp(node, memoryTier, folder, nextZ(), warnings));

        case "box", "solid":
          if (!node.has.name || !node.has.width || !node.has.height)
          {
            warnings.push("跳过缺少 name/width/height 的 solid 节点");
            continue;
          }
          props.push({
            name: node.att.name,
            assetPath: node.has.color ? node.att.color : "#FFFFFF",
            position: [attrFloat(node, "x", 0), attrFloat(node, "y", 0)],
            zIndex: nextZ(),
            scale: [attrFloat(node, "width", 1), attrFloat(node, "height", 1)],
            scroll: scrollOf(node),
            isPixel: false,
            cne: {
              node: "solid",
              memoryTier: memoryTier,
              width: attrFloat(node, "width", 1),
              height: attrFloat(node, "height", 1)
            }
          });

        case "boyfriend", "bf", "player":
          Reflect.setField(characters, "bf", makeCharNode(node, "bf", isCne));
          charSeen.set("bf", true);

        case "girlfriend", "gf":
          Reflect.setField(characters, "gf", makeCharNode(node, "gf", isCne));
          charSeen.set("gf", true);

        case "dad", "opponent":
          Reflect.setField(characters, "dad", makeCharNode(node, "dad", isCne));
          charSeen.set("dad", true);

        case "character", "char":
          if (!node.has.name)
          {
            warnings.push("跳过缺少 name 的 character 节点");
            continue;
          }
          var key = node.att.name;
          Reflect.setField(characters, key, makeCharNode(node, key, isCne));
          charSeen.set(key, true);

        default:
          // ratings / combo / extension 等节点在 V-Slice 侧没有对应物，记录下来不丢信息
          if (node.name != "ratings" && node.name != "combo" && node.name != "use-extension" && node.name != "extension" && node.name != "ext")
            warnings.push("未处理的节点 <" + node.name + ">，已忽略");
      }
    }
  }

  static function makeProp(node:Access, memoryTier:String, folder:String, zIndex:Int, warnings:Array<String>):Dynamic
  {
    var sprite = node.att.sprite;
    var anims:Array<Dynamic> = [];

    for (child in node.elements)
    {
      if (child.name != "anim") continue;
      var indices:Array<Int> = [];
      if (child.has.indices)
      {
        for (part in child.att.indices.split(","))
        {
          var value = StringTools.trim(part);
          if (value == "") continue;
          var parsed = Std.parseInt(value);
          if (parsed != null) indices.push(parsed);
        }
      }
      anims.push({
        name: child.has.name ? child.att.name : "idle",
        prefix: child.has.anim ? child.att.anim : sprite,
        offsets: [attrFloat(child, "x", 0), attrFloat(child, "y", 0)],
        looped: !child.has.loop || child.att.loop == "true",
        frameRate: child.has.fps ? Std.parseInt(child.att.fps) : 24,
        frameIndices: indices,
        animType: child.has.animType ? child.att.animType : "framelabel"
      });
    }

    var beatInterval = node.has.beatInterval ? parseFloat(node.att.beatInterval, 0) : (node.has.interval ? parseFloat(node.att.interval, 0) : 0);
    var isOnBeat = node.has.type && node.att.type == "onbeat";

    copyPlan.push("images/" + folder + sprite + "  ->  assets/shared/gameplay/stages/" + "<stageId>/" + sprite);

    return {
      name: node.att.name,
      assetPath: sprite,
      position: [attrFloat(node, "x", 0), attrFloat(node, "y", 0)],
      zIndex: zIndex,
      scale: scaleOf(node),
      scroll: scrollOf(node),
      animations: anims,
      isPixel: false,
      flipX: node.has.flipX ? node.att.flipX == "true" : (node.has.flip ? node.att.flip == "true" : false),
      flipY: node.has.flipY ? node.att.flipY == "true" : false,
      alpha: attrFloat(node, "alpha", 1),
      angle: attrFloat(node, "angle", 0),
      blend: node.has.blend ? node.att.blend : "",
      color: node.has.color ? node.att.color : "#FFFFFF",
      danceEvery: isOnBeat ? (beatInterval <= 0 ? 1.0 : beatInterval) : 0.0,
      cne: {
        memoryTier: memoryTier,
        assetFolder: folder,
        zoomFactor: attrFloat(node, "zoomfactor", 1),
        angleFactor: attrFloat(node, "anglefactor", 1),
        updateHitbox: node.has.updateHitbox && node.att.updateHitbox == "true",
        beatInterval: beatInterval,
        beatOffset: node.has.beatOffset ? Std.parseInt(node.att.beatOffset) : 0,
        nodeType: node.has.type ? node.att.type : ""
      }
    };
  }

  static function makeChar(node:String, key:String, isCne:Bool):Dynamic
  {
    var x = 0.0, y = 0.0;
    if (isCne)
    {
      switch (key)
      {
        case "bf":
          x = CNE_DEFAULT_BF_X; y = CNE_DEFAULT_BF_Y;
        case "dad":
          x = CNE_DEFAULT_DAD_X; y = CNE_DEFAULT_DAD_Y;
        case "gf":
          x = CNE_DEFAULT_GF_X; y = CNE_DEFAULT_GF_Y;
      }
    }

    var camOffsets = switch (key)
    {
      case "bf": [-100.0, -100.0];
      case "dad": [100.0, -100.0];
      default: [0.0, 0.0];
    };

    return {
      zIndex: 0,
      scale: 1,
      position: [x, y],
      cameraOffsets: camOffsets,
      scroll: [1.0, 1.0],
      alpha: 1.0,
      angle: 0.0,
      flipX: key == "bf",
      cne: {
        rawPosition: [x, y],
        anchor: isCne ? "topleft" : "feet",
        camxoffset: camOffsets[0],
        camyoffset: camOffsets[1],
        charSpacingX: 20.0,
        charSpacingY: 0.0,
        skewX: 0.0,
        skewY: 0.0,
        zoomFactor: 1.0,
        fromXml: false
      }
    };
  }

  static function makeCharNode(node:Access, key:String, isCne:Bool):Dynamic
  {
    var base:Dynamic = makeChar(node.name, key, isCne);
    var x = attrFloat(node, "x", base.cne.rawPosition[0]);
    var y = attrFloat(node, "y", base.cne.rawPosition[1]);

    base.position = [x, y];
    base.scale = scaleOf(node);
    base.scroll = scrollOf(node);
    base.alpha = attrFloat(node, "alpha", 1);
    base.angle = attrFloat(node, "angle", 0);
    base.flipX = node.has.flipX ? node.att.flipX == "true" : (node.has.flip ? node.att.flip == "true" : base.flipX);
    base.cameraOffsets = [attrFloat(node, "camxoffset", base.cne.camxoffset), attrFloat(node, "camyoffset", base.cne.camyoffset)];

    base.cne.rawPosition = [x, y];
    base.cne.camxoffset = base.cameraOffsets[0];
    base.cne.camyoffset = base.cameraOffsets[1];
    base.cne.charSpacingX = attrFloat(node, "spacingx", 20);
    base.cne.charSpacingY = attrFloat(node, "spacingy", 0);
    base.cne.skewX = attrFloat(node, "skewx", 0);
    base.cne.skewY = attrFloat(node, "skewy", 0);
    base.cne.zoomFactor = attrFloat(node, "zoomfactor", 1);
    base.cne.fromXml = true;
    return base;
  }

  static function scrollOf(node:Access):Array<Float>
  {
    var sx = node.has.scroll ? parseFloat(node.att.scroll, 1) : (node.has.scrollx ? parseFloat(node.att.scrollx, 1) : 1.0);
    var sy = node.has.scroll ? parseFloat(node.att.scroll, 1) : (node.has.scrolly ? parseFloat(node.att.scrolly, 1) : 1.0);
    return [sx, sy];
  }

  static function scaleOf(node:Access):Dynamic
  {
    if (node.has.scalex || node.has.scaley)
      return [
        node.has.scalex ? parseFloat(node.att.scalex, 1) : (node.has.scale ? parseFloat(node.att.scale, 1) : 1.0),
        node.has.scaley ? parseFloat(node.att.scaley, 1) : (node.has.scale ? parseFloat(node.att.scale, 1) : 1.0)
      ];
    if (node.has.scale) return parseFloat(node.att.scale, 1);
    return 1.0;
  }

  static function attrFloat(node:Access, name:String, fallback:Float):Float
  {
    return node.has.resolve(name) ? parseFloat(node.att.resolve(name), fallback) : fallback;
  }

  static function parseFloat(value:String, fallback:Float):Float
  {
    var parsed = Std.parseFloat(value);
    return Math.isNaN(parsed) ? fallback : parsed;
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