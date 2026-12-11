package funkin.cne;

import flixel.FlxState;
import funkin.Paths;
import openfl.utils.AssetType;
import openfl.utils.Assets;
import polymod.Polymod;

/**
 * CNE 的 `[StateRedirects]` 支持（副系统）。
 *
 * 读取模组 `data/config/modpack.ini` 里的：
 *   [StateRedirects]
 *   FreeplayState="myFreeplay"
 *   [StateRedirects.force]
 *   ...
 *
 * 之后引擎里每一处 `FlxG.switchState(...)` 都先经过 `wrap('FreeplayState', factory)`：
 * - 没有规则：原样返回，代价是一次 Map 查空；
 * - 有规则且目标能解析成引擎内的类：换成那个类；
 * - 有规则但目标只是名字：换成 CneScriptedState，去跑 `data/states/<名字>.hx`。
 */
class CneStateRedirect
{
  public static var enabled:Bool = true;

  /**
   * 永远交还给 V-Slice 自己的状态：结算/总结画面、设置。
   * 贴纸转场（stickerPack）不在 state 层，所以这里不需要管。
   */
  static var PROTECTED:Array<String> = ['ResultState', 'OptionsState', 'SaveOptionsState', 'OptionsSubState'];

  static var rules:Map<String, String> = null;

  /**
   * 解析所有已加载模组的 modpack.ini。只会真正执行一次。
   */
  public static function load():Void
  {
    if (rules != null) return;
    rules = new Map<String, String>();

    try
    {
      var fs = Polymod.getFileSystem();
      if (fs == null) return;

      var candidates:Array<String> = ['/data/config/modpack.ini', 'data/config/modpack.ini'];
      for (path in candidates)
      {
        if (!fs.exists(path)) continue;
        var content:Null<String> = fs.getFileContent(path);
        if (content == null || content.length == 0) continue;
        parse(content);
        break;
      }
    }
    catch (e:Dynamic)
    {
      trace('WARN: 读取 modpack.ini 失败: $e');
    }

    if (rules.keys().hasNext()) trace('[CNE] StateRedirects: ${rules.toString()}');
  }

  static function parse(text:String):Void
  {
    var section:String = '';

    for (raw in text.split('\n'))
    {
      var line:String = StringTools.trim(raw);
      if (line.length == 0) continue;
      if (line.startsWith(';') || line.startsWith('#')) continue;

      if (line.startsWith('['))
      {
        var end:Int = line.indexOf(']');
        section = (end > 0) ? line.substring(1, end) : '';
        continue;
      }

      if (section != 'StateRedirects' && section != 'StateRedirects.force') continue;

      var eq:Int = line.indexOf('=');
      if (eq <= 0) continue;

      var key:String = StringTools.trim(line.substring(0, eq));
      var value:String = StringTools.trim(line.substring(eq + 1));
      value = value.split('"').join('');
      value = value.split("'").join('');

      if (key.length == 0 || value.length == 0) continue;

      // force 覆盖普通重定向；普通重定向先到先得。
      if (section == 'StateRedirects.force' || !rules.exists(key)) rules.set(key, value);
    }
  }

  public static function get(stateName:String):Null<String>
  {
    if (!enabled || stateName == null) return null;
    load();
    return rules.get(stateName);
  }

  /**
   * CNE 侧是否真的提供了这个状态的脚本：`data/states/<name>.hx` 或 `.hxc`。
   */
  public static function existsCneState(name:String):Bool
  {
    if (name == null || name.length == 0) return false;
    return Assets.exists(Paths.file('data/states/' + name + '.hx', AssetType.TEXT), AssetType.TEXT)
      || Assets.exists(Paths.file('data/states/' + name + '.hxc', AssetType.TEXT), AssetType.TEXT);
  }

  /**
   * 包一层状态切换。互斥规则：
   * 1. 保护名单（结算/总结画面、设置）永远走 V-Slice，不看任何重定向；
   * 2. 目标能被解析成类（V-Slice 侧 mod 提供的 hx/hxc 脚本类）→ 用 V-Slice 的，不再查 CNE；
   * 3. 否则 CNE 侧真有 `data/states/<name>.hx|.hxc` → 用 CNE 脚本状态，V-Slice 的界面不再介入；
   * 4. 两边都没有 → 原样。
   */
  public static function wrap(stateName:String, factory:Void->FlxState):Void->FlxState
  {
    if (!enabled || !funkin.Preferences.cneCompat) return factory;

    if (PROTECTED.contains(stateName))
    {
      return factory;
    }

    var target:Null<String> = get(stateName);
    if (target == null) return factory;

    // 第一优先：V-Slice 侧存在同名类（含 mod 提供的 scripted class）。
    var cls:Null<Class<Dynamic>> = null;
    try
    {
      cls = Type.resolveClass(target);
    }
    catch (e:Dynamic)
    {
      cls = null;
    }

    if (cls != null)
    {
      trace('[CNE] 状态重定向: $stateName -> $target（V-Slice 侧，屏蔽 CNE）');
      return function():FlxState {
        return cast Type.createInstance(cls, []);
      };
    }

    // 第二优先：CNE 侧确实有脚本文件，接管这个界面。
    if (existsCneState(target))
    {
      trace('[CNE] 状态重定向: $stateName -> $target（CNE 脚本状态，屏蔽 V-Slice 界面）');
      return function():FlxState {
        return new CneScriptedState(target);
      };
    }

    // 两边都没有实现，交还给 V-Slice。
    trace('[CNE] 状态重定向目标不存在，已交还原状态: $stateName -> $target');
    return factory;
  }
}