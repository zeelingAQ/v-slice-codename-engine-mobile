package funkin.cne;

#if CNE_GAME

import lime.system.System as LimeSystem;

/**
 * 黑屏排查专用：把每一步同步写进手机上的文本文件。
 *
 * 为什么非要写文件 —— create() 卡住时主线程不再出帧，屏幕上的诊断字永远停在上一帧，
 * 所以「卡在哪一步」根本画不出来；而文件写入是同步的，卡死之前的内容一定已经落盘。
 *
 * 下次启动时 CneBootState 会把上一轮日志的尾部直接画到屏幕上，不需要 adb 就能读。
 * 同时另开一个后台线程每 250ms 写心跳：
 *   - 心跳一直在跳 → 主线程卡在某一步（进程还活着）
 *   - 心跳也停了   → 整个进程被冻住（GC / 原生层死锁）
 * 排查结束把本类与相关调用删掉即可。
 */
class CneLog
{
	static var out:haxe.io.Output = null;
	static var hbOut:haxe.io.Output = null;

	static var resolved:Bool = false;
	static var path:String = null;

	static var beats:Int = 0;
	static var beatStart:Float = 0;
	static var beatThreadStarted:Bool = false;
	static var stopped:Bool = false;

	public static function filePath():String
	{
		if (resolved) return path;
		resolved = true;

		try
		{
			var d = LimeSystem.documentsDirectory;
			if (d != null && d.length > 0) path = d + '/cne-probe.log';
		}
		catch (e:Dynamic) {
				// ignore
			}

		if (path == null)
		{
			try
			{
				path = LimeSystem.applicationStorageDirectory + '/cne-probe.log';
			}
			catch (e:Dynamic)
			{
				path = null;
			}
		}

		if (path == null) path = './cne-probe.log';
		return path;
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

			hbOut = sys.io.File.write(path + '.hb', false);
			hbOut.writeString('## heartbeat start\n');
			hbOut.flush();
		}
		catch (e:Dynamic)
		{
			out = null;
			hbOut = null;
		}
		beats = 0;
		beatStart = haxe.Timer.stamp();
		stopped = false;
		startBeat();
		#end
	}

	public static function write(s:String):Void
	{
		#if sys
		if (out == null) return;
		try
		{
			out.writeString(s + '\n');
			out.flush();
			trace('[CneLog] ' + s);
		}
		catch (e:Dynamic) {
				// ignore
			}
		#end
	}

	public static function done():Void
	{
		stopped = true;
		write('## create returned ok');
	}

	static function startBeat():Void
	{
		#if sys
		if (beatThreadStarted) return;
		beatThreadStarted = true;
		sys.thread.Thread.create(function()
		{
			while (!stopped)
			{
				Sys.sleep(0.25);
				beats++;
				if (hbOut == null) continue;
				try
				{
					hbOut.writeString('HB ' + beats + ' t=' + Std.int((haxe.Timer.stamp() - beatStart) * 1000) + 'ms\n');
					hbOut.flush();
				}
				catch (e:Dynamic) {
				// ignore
			}
			}
		});
		#end
	}

	/** 读上一轮日志尾部（跳过心跳行），给启动页显示 */
	public static function tail(n:Int):String
	{
		#if sys
		try
		{
			var p = filePath();
			if (!sys.FileSystem.exists(p)) return '(first run, no log yet)';

			var lines = sys.io.File.getContent(p).split('\n');
			var keep:Array<String> = [];
			for (l in lines)
			{
				var s = StringTools.trim(l);
				if (s.length == 0 || StringTools.startsWith(s, 'HB ')) continue;
				keep.push(s);
			}
			if (keep.length > n) keep = keep.slice(keep.length - n);

			var hb = '';
			try
			{
				var hp = p + '.hb';
				if (sys.FileSystem.exists(hp))
				{
					var last = '';
					for (l in sys.io.File.getContent(hp).split('\n'))
						if (StringTools.startsWith(l, 'HB ')) last = l;
					if (last != '') hb = '\n' + last;
				}
			}
			catch (e:Dynamic) {
				// ignore
			}

			return keep.join('\n') + hb;
		}
		catch (e:Dynamic) return '(log read failed: ' + Std.string(e) + ')';
		#else
		return '(no sys)';
		#end
	}
}

#end
