package funkin.cne;

#if CNE_GAME

import openfl.net.SharedObject;

/**
 * 黑屏/闪退排查专用日志。
 *
 * 三通道：
 *   1. trace → logcat（有 adb 时能看）；
 *   2. 内存环形缓冲 + 屏幕 overlay（本次运行内实时可见）；
 *   3. SharedObject（跨启动持久化，下一次开机的启动页会把上一轮的尾巴打出来）。
 *
 * 关键教训：
 *   - #48/#49 开心跳线程 → 整进程消失（后来证明线程不是主因，但仍不要用）；
 *   - #50 用 LimeSystem.documentsDirectory + sys.io.File 读旧日志 → 第 2 帧直接把进程带走；
 *   - 所以这里不碰 lime.system.System、不碰 sys.io.File，只用 SharedObject（游戏存档那套，
 *     lime 自己的实现，安卓上长期稳定）。
 *
 * 崩溃/卡死发生在主线程同步代码里时，这一帧根本来不及画 —— 只能靠 SharedObject
 * 把「最后一步」留到下一次启动再显示。
 */
class CneLog
{
	static var ring:Array<String> = [];
	static var so:SharedObject = null;
	static var soBroken:Bool = false;

	public static var lastErr:String = null;
	public static var count:Int = 0;

	/** 关掉它就不再落盘（排查结束后可置 false） */
	public static var persist:Bool = true;

	static inline var KEEP:Int = 60;

	static function open():Void
	{
		if (so != null || soBroken) return;
		try
		{
			so = SharedObject.getLocal('cneProbe');
		}
		catch (e:Dynamic)
		{
			soBroken = true;
			lastErr = 'SharedObject: ' + Std.string(e);
		}
	}

	static function savedLines():Array<String>
	{
		open();
		if (so == null) return [];
		try
		{
			var a = so.data.lines;
			if (a == null) return [];
			return cast a;
		}
		catch (e:Dynamic)
		{
			return [];
		}
	}

	/** 上一轮（上一次进程）留下的最后 n 条；读完顺手清空，让下一轮只记这一次 */
	public static function previous(n:Int = 30):String
	{
		var a = savedLines();
		if (a.length == 0) return '(no previous run log)';

		var start = a.length - n;
		if (start < 0) start = 0;

		var out:Array<String> = [];
		var i = start;
		while (i < a.length)
		{
			out.push(a[i]);
			i++;
		}
		return out.join('\n');
	}

	/** 清空持久化日志（新一轮开始） */
	public static function clearPersist():Void
	{
		open();
		if (so == null) return;
		try
		{
			so.data.lines = [];
		}
		catch (e:Dynamic) {}
	}

	public static function filePath():String
		return '(SharedObject: cneProbe)';

	public static function pathText():String
		return '(SharedObject: cneProbe)';

	public static function startRun():Void
		count = 0;

	public static function write(s:String):Void
	{
		count++;
		var line = '[' + count + '] ' + s;
		trace('[CneLog] ' + s);
		ring.push(line);
		while (ring.length > 240) ring.shift();
		CneOverlay.add(s);

		if (!persist) return;
		open();
		if (so == null) return;
		try
		{
			var a:Array<String> = savedLines();
			a.push(line);
			while (a.length > KEEP) a.shift();
			so.data.lines = a;
			so.flush();
		}
		catch (e:Dynamic)
		{
			lastErr = 'flush: ' + Std.string(e);
			soBroken = true;
		}
	}

	public static function done():Void
		write('## create returned ok');

	public static function tail(n:Int):String
	{
		if (ring.length == 0) return '(empty)';
		var start = ring.length - n;
		if (start < 0) start = 0;
		var out:Array<String> = [];
		var i = start;
		while (i < ring.length)
		{
			out.push(ring[i]);
			i++;
		}
		return out.join('\n');
	}
}

#end
