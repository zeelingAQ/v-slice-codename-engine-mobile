package funkin.cne;

import funkin.options.Options;
import funkin.Preferences;
import funkin.save.Save;

/**
 * CNE 的 `funkin.options.Options` 和 V-Slice 的 `funkin.Preferences`
 * 是两套独立的设置存储。实际游玩（CNE PlayState/Stage/StrumLine）读的是 Options，
 * 而主菜单里的选项页读写的是 Preferences。
 *
 * 两边只有 4 个字段重叠（downscroll / autoPause / framerate / naughtyness），
 * 不推一下就会出现"暂停里改了下滚、主菜单里还显示旧值"这种不一致。
 * 这里单向往 Preferences 推一次，以 Options（真正生效的那套）为准。
 */
class CnePrefsBridge
{
	public static function optionsToPreferences():Void
	{
		// Save.instance 是 get 访问器，内部会自动 load，不会返回 null
		try
		{
			if (Preferences.downscroll != Options.downscroll) Preferences.downscroll = Options.downscroll;
			if (Preferences.naughtyness != Options.naughtyness) Preferences.naughtyness = Options.naughtyness;

			#if !mobile
			if (Preferences.autoPause != Options.autoPause) Preferences.autoPause = Options.autoPause;
			if (Preferences.framerate != Options.framerate) Preferences.framerate = Options.framerate;
			#end
		}
		catch (e:Dynamic) {}
	}
}
