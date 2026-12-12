package funkin.backend.utils;

/**
 * [compat] CNE 的帮助页用 `Markdown.markdownToHtml` 做排版，但 FunkinCrew 的依赖树里没有这个库。
 * 这里退化成「转义 + 换行」，保证编辑器/帮助页能渲染且不崩（不做真正的 Markdown 解析）。
 */
final class Markdown {
	public static function markdownToHtml(md:String):String {
		if (md == null) return '';
		var out = StringTools.htmlEscape(md);
		out = out.split('\r\n').join('\n');
		out = out.split('\n\n').join('<br/><br/>');
		out = out.split('\n').join('<br/>');
		return out;
	}
}
