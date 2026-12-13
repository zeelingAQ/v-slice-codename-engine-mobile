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
	static var soA:SharedObject = null;
	static var soB:SharedObject = null;
	static var soBroken:Bool = false;
	static var brokenA:Bool = false;
	static var brokenB:Bool = false;

	public static inline var MARKER:String = '### RUN START ###';

	public static var lastErr:String = null;
	public static var count:Int = 0;

	/** 关掉它就不再落盘（排查结束后可置 false） */
	public static var persist:Bool = true;

	static inline var KEEP:Int = 120;

	static function open():Void
	{
		if (soA == null && !brokenA)
		{
			try
			{
				soA = SharedObject.getLocal('cneProbe');
			}
			catch (e:Dynamic)
			{
				brokenA = true;
				lastErr = 'A open: ' + Std.string(e);
			}
		}
		if (soB == null && !brokenB)
		{
			try
			{
				soB = SharedObject.getLocal('cneProbeB');
			}
			catch (e:Dynamic)
			{
				brokenB = true;
				lastErr = 'B open: ' + Std.string(e);
			}
		}
		if (brokenA && brokenB) soBroken = true;
	}

	static function linesOf(so:SharedObject):Array<String>
	{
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

	static function savedLines():Array<String>
	{
		open();
		var a = soA != null ? linesOf(soA) : [];
		var b = soB != null ? linesOf(soB) : [];
		return a.length >= b.length ? a : b;
	}

	public static function statusText():String
		return 'persist A=' + (brokenA ? 'BROKEN' : (soA == null ? 'null' : 'ok'))
			+ ' B=' + (brokenB ? 'BROKEN' : (soB == null ? 'null' : 'ok'))
			+ (lastErr == null ? '' : ' err=' + lastErr);

	static function tailOf(a:Array<String>, n:Int):String
	{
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

	/**
	 * 上一轮（上一次进程）留下的最后 n 条。
	 *
	 * probe10 修正：老版本取「最后一个 MARKER 之前」的行，恰好把上一轮自己的正文全剪掉了
	 * （上一轮自己的 MARKER 就是最后一个标记），屏幕上只剩它 MARKER 之前那 3 行 LoadingState，
	 * 所以连续两轮都只看到 [1]~[3]。现在改为取「最后一个 MARKER 之后」的行。
	 */
	public static function previousRun(n:Int = 30):String
	{
		var a = savedLines();
		if (a.length == 0) return '(no previous run log)';

		var last = -1;
		var i = a.length - 1;
		while (i >= 0)
		{
			if (a[i].indexOf(MARKER) >= 0)
			{
				last = i;
				break;
			}
			i--;
		}
		if (last < 0) return '(no marker in saved log, raw tail follows)\n' + tailOf(a, n);
		var b = a.slice(last + 1);
		if (b.length == 0) return '(previous process died right after MARKER)';
		return tailOf(b, n);
	}

	/** 双保险：不管标记，直接给落盘日志的最后 n 行 */
	public static function savedTail(n:Int = 12):String
	{
		var a = savedLines();
		if (a.length == 0) return '(empty)';
		return tailOf(a, n);
	}

	/** 清空持久化日志（新一轮开始） */
	public static function clearPersist():Void
	{
		open();
		for (so in [soA, soB])
		{
			if (so == null) continue;
			try
			{
				so.data.lines = [];
				so.flush();
			}
			catch (e:Dynamic) {}
		}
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
		append(soA, line, true);
		append(soB, line, false);
	}

	static function append(so:SharedObject, line:String, isA:Bool):Void
	{
		if (so == null) return;
		try
		{
			var a = linesOf(so);
			if (a == null) a = [];
			a.push(line);
			while (a.length > KEEP) a.shift();
			so.data.lines = a;
			so.flush();
		}
		catch (e:Dynamic)
		{
			lastErr = (isA ? 'flushA: ' : 'flushB: ') + Std.string(e);
			if (isA)
			{
				brokenA = true;
			}
			else
			{
				brokenB = true;
			}
			if (brokenA && brokenB) soBroken = true;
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
