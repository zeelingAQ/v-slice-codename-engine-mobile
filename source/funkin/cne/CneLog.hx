package funkin.cne;

#if CNE_GAME

import lime.system.System as LimeSystem;

/**
 * 黑屏/闪退排查专用：把每一步同步写进手机上的文本文件。
 *
 * 关键教训（#48 闪退）：曾经在这里开了一个 250ms 心跳线程，
 * 安卓上 `sys.thread.Thread.create` 直接把进程带走（屏幕全黑、无任何输出、直接闪退）。
 * 现在所有写入都在主线程同步完成，不再创建任何线程。
 *
 * 另外 CneBootState 把「读旧日志 / 开新日志」拆到不同的帧里，
 * 每一次危险 IO 之前画面都已经渲染过一次，卡住时屏幕上一定留着上一句。
 */
class CneLog
{
	static var out:haxe.io.Output = null;
	static var resolved:Bool = false;
	static var path:String = null;
	public static var lastErr:String = null;

	public static function filePath():String
	{
		if (resolved) return path;
		resolved = true;

		try
		{
			var d = LimeSystem.documentsDirectory;
			if (d != null && d.length > 0) path = d + '/cne-probe.log';
		}
		catch (e:Dynamic)
		{
			lastErr = 'documentsDirectory: ' + Std.string(e);
		}

		if (path == null)
		{
			try
			{
				path = LimeSystem.applicationStorageDirectory + '/cne-probe.log';
			}
			catch (e:Dynamic)
			{
				lastErr = 'applicationStorageDirectory: ' + Std.string(e);
				path = null;
			}
		}

		if (path == null) path = './cne-probe.log';
		return path;
	}

	public static function pathText():String
	{
		var p = filePath();
		return p == null ? '?' : p;
	}

	/** 开新一轮：截断旧日志（调用前记得先把上一轮的尾部读出来显示） */
	public static function startRun():Void
	{
		#if sys
		try
		{
			path = filePath();
			out = sys.io.File.write(path, false);
			out.writeString('## run start ' + Std.string(Date.now()) + '\n');
			out.flush();
		}
		catch (e:Dynamic)
		{
			lastErr = 'startRun: ' + Std.string(e);
			out = null;
		}
		#end
	}

	public static function write(s:String):Void
	{
		trace('[CneLog] ' + s);
		CneOverlay.add(s);
		#if sys
		if (out == null) return;
		try
		{
			out.writeString(s + '\n');
			out.flush();
		}
		catch (e:Dynamic)
		{
			lastErr = 'write: ' + Std.string(e);
			out = null;
		}
		#end
	}

	public static function done():Void
	{
		write('## create returned ok');
	}

	/** 读上一轮日志尾部，给启动页显示 */
	public static function tail(n:Int):String
	{
		#if sys
		try
		{
			var p = filePath();
			if (p == null || !sys.FileSystem.exists(p)) return '(first run, no log yet)';

			var lines = sys.io.File.getContent(p).split('\n');
			var keep:Array<String> = [];
			for (l in lines)
			{
				var s = StringTools.trim(l);
				if (s.length == 0) continue;
				keep.push(s);
			}
			if (keep.length > n) keep = keep.slice(keep.length - n);

			return keep.join('\n');
		}
		catch (e:Dynamic)
		{
			return '(log read failed: ' + Std.string(e) + ')';
		}
		#else
		return '(no sys)';
		#end
	}
}

#end
