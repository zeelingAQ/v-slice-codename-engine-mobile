package funkin.cne;

import openfl.utils.AssetType;
import openfl.utils.Assets;
import StringTools;

/**
 * 模组资源的「按后缀查真实路径」索引。
 *
 * 为什么需要它：V-Slice 的读取全部硬编码 `assets/data/songs/<id>/...`，
 * 而模组资源经 polymod 挂载后路径可能是 `assets/preload/...` 或 `mods/<mod>/...`，
 * 前缀对不上就一律读不到——表现就是「模组里的歌没有谱面」。
 *
 * 这里把 `Assets.list(TEXT)` 拉一次，按 `/songs/<id>/<文件名>` 后半段建索引，
 * 不管资源挂在哪个前缀下，都能找回真实 asset id。
 */
class CneModAssets
{
	static var ids:Null<Array<String>> = null;
	static var memo:Map<String, String> = new Map();
	static var misses:Map<String, Bool> = new Map();

	/** 模组挂载是启动后才发生的，早先建立的索引要作废重来 */
	public static function refresh():Void
	{
		ids = null;
		memo.clear();
		misses.clear();
		ensure();
	}

	static function ensure():Void
	{
		if (ids != null) return;

		var out:Array<String> = [];
		try
		{
			var list:Array<String> = Assets.list(AssetType.TEXT);
			if (list != null)
			{
				for (id in list)
				{
					if (id == null) continue;
					if (!StringTools.endsWith(id, '.json')) continue;
					out.push(id);
				}
			}
		}
		catch (e:Dynamic)
		{
		}

		ids = out;
	}

	static function all():Array<String>
	{
		ensure();
		var a:Null<Array<String>> = ids;
		return a == null ? [] : a;
	}

	/** `songs/foo/foo-metadata.json` 这样的相对后缀 → 真实 asset id（找不到返回 null） */
	public static function find(suffix:String):Null<String>
	{
		if (suffix == null) return null;

		if (memo.exists(suffix)) return memo.get(suffix);
		if (misses.exists(suffix)) return null;

		var withSlash:String = '/' + suffix;
		var hit:Null<String> = null;
		for (id in all())
		{
			if (id == suffix || StringTools.endsWith(id, withSlash))
			{
				hit = id;
				// 内置路径优先，模组只做兜底
				if (StringTools.startsWith(id, 'assets/data/')) break;
			}
		}

		if (hit == null) misses.set(suffix, true) else memo.set(suffix, hit);
		return hit;
	}

	public static function read(suffix:String):Null<String>
	{
		var id:Null<String> = find(suffix);
		if (id == null) return null;
		try
		{
			return Assets.getText(id);
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}

	/** 所有「`/songs/<id>/meta.json`」形态的 id（CNE 原生歌，含模组里的） */
	public static function listCneSongIds():Array<String>
	{
		var out:Array<String> = [];
		for (id in all())
		{
			var segs:Null<Array<String>> = songSegments(id);
			if (segs == null) continue;
			if (segs[1] != 'meta.json') continue;
			if (!out.contains(segs[0])) out.push(segs[0]);
		}
		return out;
	}

	/** 所有「`/songs/<id>/<id>-metadata.json`」形态的 id（V-Slice 格式歌，含模组里的） */
	public static function listVsliceSongIds():Array<String>
	{
		var out:Array<String> = [];
		for (id in all())
		{
			var segs:Null<Array<String>> = songSegments(id);
			if (segs == null) continue;
			if (segs[0].length == 0) continue;
			if (segs[1] != segs[0] + '-metadata.json') continue;
			if (!out.contains(segs[0])) out.push(segs[0]);
		}
		return out;
	}

	/** `/songs/<id>/<文件名>` → [id, 文件名] */
	static function songSegments(id:String):Null<Array<String>>
	{
		var idx:Int = id.lastIndexOf('/songs/');
		if (idx < 0) return null;
		var rest:String = id.substring(idx + 7);
		var segs:Array<String> = rest.split('/');
		if (segs.length != 2) return null;
		if (segs[0].length == 0) return null;
		return segs;
	}
}
