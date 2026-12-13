package funkin.cne;

#if CNE_GAME

/**
 * 黑屏/闪退排查专用日志（纯内存版）。
 *
 * 关键教训（#50 屏幕证据）：启动页走到第 1 帧就停住了，最后一句是
 * "frame 1 ok, reading last log next" —— 也就是说第 2 帧里的文件读取
 * （LimeSystem.documentsDirectory + sys.io.File）在安卓上把进程直接带走了。
 * native 崩溃 try/catch 抓不住，屏幕只会停在上一帧。
 *
 * 所以现在这里一行文件 IO 都没有：
 *   - 不碰 lime.system.System；
 *   - 不开文件、不写文件、不创建线程；
 *   - 只在内存里留一个环形缓冲，同时镜像到屏幕左上角的 CneOverlay。
 *
 * 排查完全依赖屏幕，用户截图即可。
 */
class CneLog
{
	static var ring:Array<String> = [];
	public static var lastErr:String = null;
	public static var count:Int = 0;

	/** 兼容旧调用点：现在没有文件了 */
	public static function filePath():String
		return '(memory only)';

	public static function pathText():String
		return '(memory only)';

	/** 兼容旧调用点：现在没有文件了 */
	public static function startRun():Void
		count = 0;

	public static function write(s:String):Void
	{
		count++;
		trace('[CneLog] ' + s);
		ring.push(s);
		while (ring.length > 240) ring.shift();
		CneOverlay.add(s);
	}

	public static function done():Void
		write('## create returned ok');

	/** 取内存里最后 n 条（重启后为空，属于预期） */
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
