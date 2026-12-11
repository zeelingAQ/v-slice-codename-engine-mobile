package funkin.cne;

import flixel.FlxState;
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
   * 包一层状态切换：只有存在对应规则时才会改变行为。
   */
  public static function wrap(stateName:String, factory:Void->FlxState):Void->FlxState
  {
    var target:Null<String> = get(stateName);
    if (target == null) return factory;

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
      trace('[CNE] 状态重定向: $stateName -> $target（引擎内类）');
      return function():FlxState {
        return cast Type.createInstance(cls, []);
      };
    }

    trace('[CNE] 状态重定向: $stateName -> $target（脚本状态）');
    return function():FlxState {
      return new CneScriptedState(target);
    };
  }
}