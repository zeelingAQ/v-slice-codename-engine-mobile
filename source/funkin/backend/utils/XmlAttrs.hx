package funkin.backend.utils;

/**
 * [兼容层] 标准 haxe Xml 没有 `attributeOrder`（那是 CNE fork 的 haxe/lime 扩展字段），
 * 这里用「删除 + 按序重建」实现等价的「序列化时属性顺序」效果。
 */
class XmlAttrs
{
	public static function setOrder(xml:Xml, order:Array<String>):Void
	{
		if (xml == null || order == null) return;

		var cur:Array<String> = [];
		var vals = new Map<String, String>();
		for (a in xml.attributes()) { cur.push(a); vals.set(a, xml.get(a)); }
		if (cur.length == 0) return;

		for (a in cur) xml.remove(a);
		for (k in order) {
			if (vals.exists(k)) { xml.set(k, vals.get(k)); vals.remove(k); }
		}
		for (k in cur) {
			if (vals.exists(k)) { xml.set(k, vals.get(k)); vals.remove(k); }
		}
	}

	public static function has(xml:Xml, name:String):Bool
		return xml != null && xml.get(name) != null;
}
