package funkin.backend.assets;

import haxe.io.Path;

import lime.utils.AssetLibrary;

import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.graphics.frames.FlxFramesCollection;
import flixel.util.typeLimit.OneOfTwo;

import animate.FlxAnimateFrames;
import animate.FlxAnimateFrames.FlxAnimateSpritemapCollection;

import funkin.backend.assets.ModsFolder;
import funkin.backend.scripting.Script;

using StringTools;

class Paths
{
	public static var assetsTree:AssetsLibraryList;

	public static var tempFramesCache:Map<String, FlxFramesCollection> = [];
	static var tempPathsCache:Map<String, Null<String>> = [];

	public static function init() {
		FlxG.signals.preStateSwitch.add(function() {
			tempFramesCache.clear();
			tempPathsCache.clear();
		});
	}

	static function getExistingPath(path:String, prefix:String, nullFail:Bool):Null<String> {
		var fixedPath = prefix + path;

		if (Assets.exists(fixedPath)) return fixedPath;
		else if (Flags.PATHS_CASE_SENSITIVE_FIX || (prefix.contains("data/config")) || (prefix.contains("data") && path.contains("config"))) {
			if (tempPathsCache.exists(fixedPath)) return tempPathsCache.get(fixedPath);

			final isFile = path.lastIndexOf(".") != -1, parts = path.split("/"), keyCache = fixedPath;
			var n = parts.length - 1, hasEndSlash = parts[n] == "", pass = true;
			if (hasEndSlash) {
				parts.pop();
				n--;
			}

			fixedPath = prefix;
			for (i => part in parts) {
				if (pass) pass = false;
				else {
					fixedPath += (i == n && !hasEndSlash) ? part : part + "/";
					continue;
				}

				final lower = part.toLowerCase(), entries = (isFile && i == n) ? assetsTree.getFiles(fixedPath) : assetsTree.getFolders(fixedPath);

				for (entry in entries) if (entry.toLowerCase() == lower) {
					pass = true;
					fixedPath += (i == n && !hasEndSlash) ? entry : entry + "/";
					break;
				}

				if (!pass) {
					if (nullFail) return tempPathsCache[keyCache] = null;
					else fixedPath += (i == n && !hasEndSlash) ? part : part + "/";
				}
			}

			return tempPathsCache[keyCache] = fixedPath;
		}
		else if (!nullFail) return fixedPath;

		return null;
	}

	public static function getPath(file:String, ?library:String, ?exts:OneOfTwo<String, Array<String>>) {
		if (exts == null)
			return library == null ? getExistingPath(file, 'assets/', false) : getExistingPath('$library/$file', '$library:assets/', false);

		var idx = file.lastIndexOf("/") + 1;
		var dir = file.substr(0, idx);
		file = file.substr(idx);

		final extArr:Array<String> = (exts is String) ? null : (cast exts);
		final ext:String = extArr != null ? extArr[0] : (cast exts);
		var fileExt:Null<String> = null;

		if ((idx = file.lastIndexOf(".")) != -1) {
			fileExt = file.substr(idx + 1);
			file = file.substr(0, idx);
		}

		dir = library == null ? getExistingPath(dir, 'assets/', false) : getExistingPath('$library/$dir', '$library:assets/', false);

		var path:String;
		if (fileExt != null && (path = getExistingPath('$file.$fileExt', dir, true)) != null) return path;

		if (extArr == null) {
			if ((path = getExistingPath('$file.$ext', dir, true)) != null) return path;
			// If incorrectly assumed if filename is an extension ex: Paths.music("Sneaky Snitch (website.com)")
			else if (fileExt != null && (path = getExistingPath('$file.$fileExt.$ext', dir, true)) != null) return path;
		}
		else {
			for (extension in extArr) {
				if ((path = getExistingPath('$file.$extension', dir, true)) != null) return path;
				else if (fileExt != null && (path = getExistingPath('$file.$fileExt.$extension', dir, true)) != null) return path;
			}
		}

		return '$dir$file.${fileExt ?? ext}';
	}

	public static inline function video(key:String, ?ext:OneOfTwo<String, Array<String>>)
		return getPath('videos/$key', null, ext != null ? ext : Flags.VIDEO_EXTS);

	public static inline function ndll(key:String)
		return getPath('ndlls/$key.ndll');

	public static inline function file(file:String, ?library:String)
		return getPath(file, library);

	public static inline function txt(key:String, ?library:String)
		return getPath('data/$key.txt', library);

	public static inline function pack(key:String, ?library:String)
		return getPath('data/$key.pack', library);

	public static inline function ini(key:String, ?library:String)
		return getPath('data/$key.ini', library);

	public static inline function fragShader(key:String, ?library:String)
		return getPath('shaders/$key.frag', library);

	public static inline function vertShader(key:String, ?library:String)
		return getPath('shaders/$key.vert', library);

	public static inline function xml(key:String, ?library:String)
		return getPath('data/$key.xml', library);

	/**
	 * CNE 模组布局里的 XML 路径（`data/cne/<key>.xml`）。
	 * 本项目打包的 CNE 模组把角色/舞台放在 `data/cne/` 下，和 CNE 原生的 `data/` 平铺不同。
	 */
	public static inline function xmlCne(key:String, ?library:String)
		return getPath('data/cne/$key.xml', library);

	/**
	 * 依次试这些资源 id，返回第一个真实存在的；全都不存在返回 null。
	 * 用于「CNE 路径约定」和「V-Slice 资源实际摆放位置」对不上的地方。
	 */
	/**
	 * CNE 短名变体：模组里常写 `<character sprite="bf">` / `stage="qtstage"`，而资源和目录却是
	 * `cne-bf` / `data/cne/...`，或者反过来。这里给出「同名、加 cne- 前缀、去 cne- 前缀」三个候选，
	 * 只在正常路径找不到时才按顺序回退，不改变任何已存在的加载路径。
	 */
	public static function nameVariants(name:String):Array<String> {
		var out:Array<String> = [];
		if (name == null || name.length == 0) return out;
		out.push(name);
		if (name.startsWith('cne-')) {
			out.push(name.substr(4));
		} else {
			out.push('cne-' + name);
		}
		var slash:Int = name.lastIndexOf('/');
		if (slash >= 0) {
			var parent:String = name.substr(0, slash);
			var base:String = name.substr(slash + 1);
			if (base.startsWith('cne-')) out.push(parent + '/' + base.substr(4));
			else out.push(parent + '/cne-' + base);
		}
		return out;
	}

	/**
	 * 按 CNE 的两套目录约定（`data/<section>/` 与 `data/cne/<section>/`）加上短名变体找 XML。
	 * 全都没有返回 null。
	 */
	public static function xmlAny(section:String, name:String):Null<String> {
		for (v in nameVariants(name)) {
			var p = firstExists([xml('$section/$v'), xmlCne('$section/$v')]);
			if (p != null) return p;
		}
		return null;
	}

	public static function firstExists(paths:Array<Null<String>>):Null<String> {
		for (p in paths)
			if (p != null && Assets.exists(p)) return p;
		return null;
	}

	public static inline function json(key:String, ?library:String)
		return getPath('data/$key.json', library);

	public static inline function ps1(key:String, ?library:String)
		return getPath('data/$key.ps1', library);

	static public function sound(key:String, ?library:String, ?ext:OneOfTwo<String, Array<String>>)
		return getPath('sounds/$key', library, ext != null ? ext : Flags.SOUND_EXTS);

	public static inline function soundRandom(key:String, min:Int, max:Int, ?library:String)
		return sound(key + FlxG.random.int(min, max), library);

	inline static public function music(key:String, ?library:String, ?ext:OneOfTwo<String, Array<String>>)
		return getPath('music/$key', library, ext != null ? ext : Flags.SOUND_EXTS);

	inline static public function voices(song:String, ?difficulty:String, ?suffix:String = "", ?ext:OneOfTwo<String, Array<String>>) {
		if (difficulty == null) difficulty = Flags.DEFAULT_DIFFICULTY;
		var exts = ext != null ? ext : Flags.SOUND_EXTS;
		var diff = getPath('songs/$song/song/Voices$suffix-${difficulty}', null, exts);
		if (Assets.exists(diff)) return diff;
		var plain = getPath('songs/$song/song/Voices$suffix', null, exts);
		if (Assets.exists(plain)) return plain;
		// [unify] 有些 CNE 模组把音频直接放在 songs/<song>/ 下（没有 song/ 子目录）
		var flat = getPath('songs/$song/Voices$suffix', null, exts);
		return Assets.exists(flat) ? flat : plain;
	}

	inline static public function inst(song:String, ?difficulty:String, ?suffix:String = "", ?ext:OneOfTwo<String, Array<String>>) {
		if (difficulty == null) difficulty = Flags.DEFAULT_DIFFICULTY;
		var exts = ext != null ? ext : Flags.SOUND_EXTS;
		var diff = getPath('songs/$song/song/Inst$suffix-${difficulty}', null, exts);
		if (Assets.exists(diff)) return diff;
		var plain = getPath('songs/$song/song/Inst$suffix', null, exts);
		if (Assets.exists(plain)) return plain;
		// [unify] 有些 CNE 模组把音频直接放在 songs/<song>/ 下（没有 song/ 子目录）
		var flat = getPath('songs/$song/Inst$suffix', null, exts);
		return Assets.exists(flat) ? flat : plain;
	}

	static public function image(key:String, ?library:String, checkForAtlas:Bool = true, ?ext:OneOfTwo<String, Array<String>>) {
		final defaultPath = getPath('images/$key', library, ext != null ? ext : Flags.IMAGE_EXTS);
		if (checkForAtlas) {
			final ogExt = Path.extension(defaultPath);
			var atlasPath = getPath('images/$key/spritemap1', library, ext != null ? ext : Flags.IMAGE_EXTS);
			var multiplePath = getPath('images/$key/1', library, ext != null ? ext : Flags.IMAGE_EXTS);
			if (atlasPath != null && Assets.exists(atlasPath)) return atlasPath.substr(0, atlasPath.length - 15) + '.$ogExt';
			if (multiplePath != null && Assets.exists(multiplePath)) return multiplePath.substr(0, multiplePath.length - 6) + '.$ogExt';
		}
		return defaultPath;
	}

	public static inline function script(key:String, ?library:String, isAssetsPath:Bool = false) {
		var scriptPath = isAssetsPath ? key : getPath(key, library);
		if (!Assets.exists(scriptPath)) {
			var p:String;
			for(ex in Script.scriptExtensions) {
				if (Assets.exists(p = scriptPath + '.' + ex)) {
					scriptPath = p;
					break;
				}
			}
		}
		return scriptPath;
	}

	static public function chart(song:String, ?difficulty:String, ?variant:String):String
	{
		difficulty = (difficulty != null ? difficulty : Flags.DEFAULT_DIFFICULTY);

		return getPath('songs/$song/charts/${variant != null ? variant + "/" : ""}$difficulty.json', null);
	}

	public static function character(character:String):String {
		return getPath('data/characters/$character.xml', null);
	}

	/**
	 * Gets the name of a registered font.
	 * @param font The font's path (if it's already passed as a font name, the same name will be returned)
	 */
	inline static public function getFontName(font:String) {
		return Assets.exists(font, FONT) ? Assets.getFont(font).fontName : font;
	}

	public static inline function font(key:String) {
		return getPath('fonts/$key');
	}

	public static inline function obj(key:String) {
		return getPath('models/$key.obj');
	}

	public static inline function dae(key:String) {
		return getPath('models/$key.dae');
	}

	public static inline function md2(key:String) {
		return getPath('models/$key.md2');
	}

	public static inline function md5(key:String) {
		return getPath('models/$key.md5');
	}

	public static inline function awd(key:String) {
		return getPath('models/$key.awd');
	}

	inline static public function getSparrowAtlas(key:String, ?library:String, ?ext:OneOfTwo<String, Array<String>>)
		return FlxAtlasFrames.fromSparrow(image(key, library, ext), file('images/$key.xml', library));

	inline static public function getAnimateAtlasAlt(key:String, ?settings:FlxAnimateSettings, ?unique:Bool)
		return FlxAnimateFrames.fromAnimate(key, null, null, null, unique, settings);

	inline static public function getSparrowAtlasAlt(key:String, ?ext:OneOfTwo<String, Array<String>>)
		return FlxAtlasFrames.fromSparrow('$key.${ext != null ? ext : Flags.IMAGE_EXTS[0]}', '$key.xml');

	inline static public function getPackerAtlas(key:String, ?library:String, ?ext:OneOfTwo<String, Array<String>>)
		return FlxAtlasFrames.fromSpriteSheetPacker(image(key, library, ext), file('images/$key.txt', library));

	inline static public function getPackerAtlasAlt(key:String, ?ext:OneOfTwo<String, Array<String>>)
		return FlxAtlasFrames.fromSpriteSheetPacker('$key.${ext != null ? ext : Flags.IMAGE_EXTS[0]}', '$key.txt');

	inline static public function getAsepriteAtlas(key:String, ?library:String, ?ext:OneOfTwo<String, Array<String>>)
		return FlxAtlasFrames.fromAseprite(image(key, library, ext), file('images/$key.json', library));

	inline static public function getAsepriteAtlasAlt(key:String, ?ext:OneOfTwo<String, Array<String>>)
		return FlxAtlasFrames.fromAseprite('$key.${ext != null ? ext : Flags.IMAGE_EXTS[0]}', '$key.json');

	static public function getAssetsRoot():String {
		return if (ModsFolder.currentModFolder != null) '${ModsFolder.modsPath}${ModsFolder.currentModFolder}';
			else assetsTree.rootDirectory;
	}

	/**
	 * Gets frames at specified path.
	 * @param key Path to the frames
	 * @param assetsPath (Additional) Whether's the key already a path to an asset.
	 * @param library (Additional) library to load the frames from.
	 */
	public static function getFrames(key:String, assetsPath:Bool = false, ?library:String, ?ext:OneOfTwo<String, Array<String>> = null, ?animateSettings:FlxAnimateSettings) {
		if (tempFramesCache.exists(key)) {
			var frames = tempFramesCache[key];
			if (frames != null && frames.parent != null && frames.parent.bitmap != null) return frames;
			else tempFramesCache.remove(key);
		}
		return tempFramesCache[key] = loadFrames(assetsPath ? key : Paths.image(key, library, true, ext), false, null, false, animateSettings);
	}

	/**
	 * Gets frames from multiple specified image with supporting all atlas types.
	 * @param sheets An array of paths to the images
	 * @param assetsPath (Additional) Whether's the key already a path to an asset.
	 * @param unique (Additional) Whenever the images should be unique in the cache.
	 * @param key (Additional) Key for the returned frames in the cache, although the frames are still cached normally.
	 *  If, left undefined, the key will the be joint sheets argument that is passed
	 * @param skipMulti (Additional) Whenever the multi spritesheet check should be skipped.
	 * @param ext (Additional) Extension(s) of the images.
	 * @return FlxFramesCollection Frames
	**/
	public static function getMultiFrames(sheets:Array<String>, assetsPath:Bool = false, ?unique:Bool = false, ?key:String = null,
			?skipMulti:Bool = false, ?ext:OneOfTwo<String, Array<String>> = null, ?animateSettings:FlxAnimateSettings):FlxFramesCollection
	{
		final cacheKey = key != null ? key : "combo/" + sheets.join(",");

		var asset:FlxAtlasFrames = cast tempFramesCache.get(cacheKey);

		if (asset != null && asset.parent != null && !asset.parent.isDestroyed) return asset;
		else {
			tempFramesCache.remove(cacheKey);
			asset = null;
		}

		if (!unique) {
			final graphic = FlxG.bitmap.get(cacheKey);
			if (graphic != null && (asset = graphic.atlasFrames) != null) {
				tempFramesCache.set(cacheKey, asset);
				return asset;
			}
		}

		final frameCollections:Array<FlxFramesCollection> = [];

		for (key in sheets) {
			final path = assetsPath ? key : image(key, null, true, ext);
			#if CNE_GAME funkin.cne.CneLog.write('multi: sheet resolve ' + key + ' -> ' + path); #end

			var frames:FlxFramesCollection;
			if (!unique && tempFramesCache.exists(key)) {
				if ((frames = tempFramesCache.get(key)) != null && frames.parent != null && !frames.parent.isDestroyed) {
					if ((frames is FlxAnimateFrames) && asset == null) asset = cast frames;
					frameCollections.push(frames);
					continue;
				}
				else
					tempFramesCache.remove(key);
			}

			frames = loadFrames(path, unique, null, false, skipMulti, animateSettings);
			if (frames == null) {
				Logs.warn('There is no Bitmap asset for "$path". Skipping...');
				continue;
			}
			// 单个 sheet 也要写回缓存：否则多 sheet 组合（如 alphabet 字体）每次都整张重新解析，
			// 每个字母各来一遍就是几十次 866x861 位图重建，暂停菜单会直接卡住。
			if (!unique && !(frames is FlxAnimateFrames)) tempFramesCache.set(key, frames);

			#if CNE_GAME funkin.cne.CneLog.write('multi: sheet done ' + path); #end
			if ((frames is FlxAnimateFrames) && asset == null) asset = cast frames;
			frameCollections.push(frames);
		}

		if (frameCollections.length == 1 && (key == null || key == cacheKey))
			return unique ? frameCollections[0] : tempFramesCache[cacheKey] = frameCollections[0];

		if (asset == null) {
			asset = new FlxAtlasFrames(FlxGraphic.fromRectangle(1, 1, 0, unique, cacheKey));
		}
		else {
			@:privateAccess asset.parent.key = cacheKey;
			asset.parent.unique = unique;
			asset.parent.bitmap = new openfl.display.BitmapData(1, 1, true, 0);
			asset.parent.addFrameCollection(asset);
			FlxG.bitmap.addGraphic(asset.parent);
		}

		asset.parent.destroyOnNoUse = false;

		for (frames in frameCollections) asset.addAtlas(cast frames); // wont compile in hashlink because of mismatch type

		if (!unique) tempFramesCache.set(cacheKey, asset);
		return asset;
	}

	/**
	 * Checks if the images needed for using getFrames() exist.
	 * @param key Path to the image
	 * @param checkAtlas Whenever to check for the Animation.json file (used in FlxAnimate)
	 * @param assetsPath Whenever to use the raw path or to pass it through Paths.image()
	 * @param library (Additional) library to load the frames from.
	 * @return True if the images exist, false otherwise.
	**/
	public static function framesExists(key:String, checkAtlas:Bool = false, checkMulti:Bool = true, assetsPath:Bool = false, ?library:String) {
		var path = assetsPath ? key : Paths.image(key, library, true);

		var noExt = Path.withoutExtension(path);
		var ext = Path.extension(path);

		if (checkAtlas && Assets.exists('$noExt/Animation.json'))
			return true;
		if (checkMulti && Assets.exists('$noExt/1.$ext'))
			return true;
		if (Assets.exists('$noExt.xml'))
			return true;
		if (Assets.exists('$noExt.txt'))
			return true;
		if (Assets.exists('$noExt.json'))
			return true;
		return false;
	}
	
	/**
	 * Unintended for future normal usage, use getMultiFrames or loadMultiFrames instead.
	 * 
	 * Loads frames from a specific image path. Supports Sparrow Atlases, Packer Atlases, and multiple spritesheets.
	 * @param path Path to the image
	 * @param Unique Whenever the image should be unique in the cache
	 * @param Key Key to the image in the cache
	 * @param SkipAtlasCheck Whenever the atlas check should be skipped.
	 * @param SkipMultiCheck Whenever the multi spritesheet check should be skipped.
	 * @return FlxFramesCollection Frames
	 */
	static function loadFrames(path:String, Unique:Bool = false, Key:String = null, SkipAtlasCheck:Bool = false, SkipMultiCheck:Bool = false,
			Ext:String = null, ?animateSettings:FlxAnimateSettings):FlxFramesCollection
	{
		var noExt = Path.withoutExtension(path);
		var ext = Ext != null ? Ext : Path.extension(path);

		if (!SkipMultiCheck && Assets.exists('$noExt/1.$ext')) {
			var cur:Int = 1;
			final finalFrames = [];
			while (Assets.exists('$noExt/$cur.$ext')) {
				finalFrames.push('$noExt/$cur.$ext');
				cur++;
			}
			return getMultiFrames(finalFrames, true, Unique,
				'$noExt/mult', true, ext, animateSettings);
		} else if (!SkipAtlasCheck && Assets.exists('$noExt/Animation.json')) {
			// ???
			if (noExt.endsWith('/')) noExt = noExt.substr(0, noExt.length - 1);
			return Paths.getAnimateAtlasAlt(noExt, animateSettings, Unique);
		}

		#if CNE_GAME funkin.cne.CneLog.write('frames: bitmap add ' + noExt + '.' + ext); #end
		var graph:FlxGraphic = FlxG.bitmap.add('$noExt.$ext', Unique, Key);
		#if CNE_GAME funkin.cne.CneLog.write('frames: bitmap ' + (graph == null ? 'NULL' : (graph.width + 'x' + graph.height))); #end
		if (graph == null) return null;

		if (Assets.exists('$noExt.xml'))
		{
			#if CNE_GAME funkin.cne.CneLog.write('frames: sparrow parse start'); #end
			var fr = FlxAtlasFrames.fromSparrow(graph, '$noExt.xml');
			#if CNE_GAME funkin.cne.CneLog.write('frames: sparrow done n=' + (fr == null ? -1 : fr.numFrames)); #end
			return fr;
		}
		else if (Assets.exists('$noExt.txt'))
			return FlxAtlasFrames.fromSpriteSheetPacker(graph, '$noExt.txt');
		else if (Assets.exists('$noExt.json'))
			return FlxAtlasFrames.fromAseprite(graph, '$noExt.json');

		return graph.imageFrame;
	}

	public static function getFolderDirectories(key:String, addPath:Bool = false, source:AssetSource = BOTH):Array<String> {
		if (!key.endsWith("/")) key += "/";
		var content = assetsTree.getFolders('assets/$key', source);
		if (addPath) {
			for(k=>e in content)
				content[k] = '$key$e';
		}
		return content;
	}
	static public function getFolderContent(key:String, addPath:Bool = false, source:AssetSource = BOTH, noExtension:Bool = false):Array<String> {
		// designed to work both on windows and web
		if (!key.endsWith("/")) key += "/";
		var content = assetsTree.getFiles('assets/$key', source);
		for (k => e in content) {
			if (noExtension) e = Path.withoutExtension(e);
			content[k] = addPath ? '$key$e' : e;
		}
		return content;
	}

	// Used in Script.hx
	@:noCompletion public static function getFilenameFromLibFile(path:String) {
		var file = new haxe.io.Path(path);
		if(file.file.startsWith("LIB_")) {
			return file.dir + "." + file.ext;
		}
		return path;
	}

	@:noCompletion public static function getLibFromLibFile(path:String) {
		var file = new haxe.io.Path(path);
		if(file.file.startsWith("LIB_")) {
			return file.file.substr(4);
		}
		return "";
	}
}

class ScriptPathInfo {
	public var file:String;
	public var library:AssetLibrary;

	public function new(file:String, library:AssetLibrary) {
		this.file = file;
		this.library = library;
	}
}
