package funkin.backend.shaders;

import haxe.Exception;

import hscript.IHScriptCustomBehaviour;
import hscript.utils.UnsafeReflect;

import openfl.display.BitmapData;
import openfl.utils.Assets as OAssets;

import flixel.addons.display.FlxRuntimeShader;
import flixel.graphics.FlxGraphic;
import flixel.util.FlxSignal.FlxTypedSignal;

/**
 * [兼容层] CNE 的 FunkinShader 继承的是 CNE 自家 flixel-addons 的 FlxRuntimeShader：
 *   - 它 override 了 `_fromFile` / `__createAssembler` / `__getParameterDefault` / `__updateGL`
 *   - 读写 `__cacheProgramId` / `_fragmentFilePath` / `_vertexFilePath` / `__glSourceAssembler`
 *   - 依赖 openfl 的 `GLSLSourceAssembler` 做 `#include` / prefix 拼接
 * FunkinCrew 的 flixel-addons 没有这套私有钩子，所以这里降级为：
 *   - GLSL 文本自己读（`Paths.fragShader` / `Paths.vertShader`），读不到再退 `shaders/<path>`
 *   - 通过 FlxRuntimeShader 的 glFragmentSource / glVertexSource 设置源码（@:privateAccess 调私有 setter）
 *   - `#include <xxx>` 与 shaderPrefix 自动拼接不再生效
 * 代价：依赖 include / prefix 的自定义 shader 会退回默认渲染（不会崩）。
 */
class FunkinShader extends FlxRuntimeShader implements IHScriptCustomBehaviour
{
	public var onGLUpdate:FlxTypedSignal<Void->Void> = new FlxTypedSignal<Void->Void>();

	public var shaderPrefix:String = "";
	public var fragmentPrefix:String = "";
	public var vertexPrefix:String = "";

	var _fragmentFilePath:String;
	var _vertexFilePath:String;

	public function new(?fragmentSource:String, ?vertexSource:String, ?version:String)
	{
		super(fragmentSource, vertexSource, version);
	}

	public static function fromFile(fragmentPath:String, ?vertexPath:String, ?version:String):FunkinShader
	{
		if (vertexPath == null)
		{
			final idx = fragmentPath.lastIndexOf(".");
			vertexPath = (idx == -1) ? fragmentPath : fragmentPath.substr(0, idx);
		}

		final shader = new FunkinShader(__read(fragmentPath, false), __read(vertexPath, true), version);
		shader._fragmentFilePath = fragmentPath;
		shader._vertexFilePath = vertexPath;
		return shader;
	}

	public function loadShaderFile(fragmentPath:String, ?vertexPath:String, ?version:String):FunkinShader
	{
		if (vertexPath == null)
		{
			final idx = fragmentPath.lastIndexOf(".");
			vertexPath = (idx == -1) ? fragmentPath : fragmentPath.substr(0, idx);
		}

		final frag = __read(fragmentPath, false);
		final vert = __read(vertexPath, true);
		if (version != null) glVersion = version;
		__applySources(frag, vert);

		_fragmentFilePath = (frag == null) ? null : fragmentPath;
		_vertexFilePath = (vert == null) ? null : vertexPath;
		return this;
	}

	@:privateAccess function __applySources(frag:String, vert:String):Void
	{
		if (frag != null && frag.length > 0) glFragmentSource = frag;
		if (vert != null && vert.length > 0) glVertexSource = vert;
	}

	static function __read(path:String, isVertex:Bool):String
	{
		if (path == null) return null;
		final candidates:Array<String> = isVertex
			? [Paths.vertShader(path), 'shaders/$path']
			: [Paths.fragShader(path), 'shaders/$path'];
		for (p in candidates)
			if (OAssets.exists(p)) return OAssets.getText(p);
		return null;
	}

	// ─────────────── hscript 接口（CNE 的 shader 脚本用 hget/hset 改 uniform）───────────────
	public function hget(name:String):Dynamic
	{
		final getter = Reflect.field(this, 'get_$name');
		if (getter != null) return UnsafeReflect.callMethodSafe(this, getter, []);
		if (Reflect.hasField(this, name)) return Reflect.getProperty(this, name);
		return null;
	}

	public function hset(name:String, val:Dynamic):Dynamic
	{
		final setter = Reflect.field(this, 'set_$name');
		if (setter != null) return UnsafeReflect.callMethodSafe(this, setter, [val]);
		if (Reflect.hasField(this, name))
		{
			Reflect.setProperty(this, name, val);
			return val;
		}
		if (val == null) return val;

		if (val is Bool) setBool(name, val);
		else if (val is Int) setInt(name, val);
		else if (val is Float) setFloat(name, val);
		else if (val is Array) setFloatArray(name, cast val);
		else if (val is BitmapData) setBitmapData(name, val);
		else if (val is FlxGraphic) setBitmapData(name, cast(val, FlxGraphic).bitmap);
		return val;
	}

	override public function thisHasField(v:String):Bool
		return Reflect.hasField(this, v);

	public function registerParameter(name:String, type:String, isUniform:Bool):Void {}

	// ─────────────── 兼容 CNE 侧的属性 ───────────────
	public var fileName(get, set):String;

	inline function get_fileName():String
		return _fragmentFilePath ?? _vertexFilePath ?? "FunkinShader";

	inline function set_fileName(v:String):String
		return _fragmentFilePath = _vertexFilePath = v;

	public var fragFileName(get, set):String;

	inline function get_fragFileName():String
		return _fragmentFilePath ?? "FunkinShader";

	inline function set_fragFileName(v:String):String
		return _fragmentFilePath = v;

	public var vertFileName(get, set):String;

	inline function get_vertFileName():String
		return _vertexFilePath ?? "FunkinShader";

	inline function set_vertFileName(v:String):String
		return _vertexFilePath = v;

	public var glslVer(get, set):String;

	inline function get_glslVer():String
		return glVersion;

	inline function set_glslVer(v:String):String
		return glVersion = v;

	public var glRawFragmentSource(get, never):String;

	inline function get_glRawFragmentSource():String
		return glFragmentSource;

	public var glRawVertexSource(get, never):String;

	inline function get_glRawVertexSource():String
		return glVertexSource;

	override public function toString():String
		return 'FunkinShader($fileName)';
}

/**
 * CNE 侧脚本/代码会 throw 这个异常做 uniform 类型校验（原本定义在 CNE 的 openfl 私有块里）。
 */
class ShaderTypeException extends Exception
{
	var has:Class<Dynamic>;
	var want:Dynamic;
	var name:String;

	public function new(name:String, has:Class<Dynamic>, want:Dynamic)
	{
		this.has = has;
		this.want = want;
		this.name = name;
		super('ShaderTypeException - Tried to set the shader uniform "${name}" as a ${Type.getClassName(has)}, but the shader uniform is a ${Std.string(want)}.');
	}
}
