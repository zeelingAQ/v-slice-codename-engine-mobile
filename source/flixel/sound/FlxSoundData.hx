package flixel.sound;

/**
 * [mig] CNE 用 `FlxSoundData.fromAssetKey(path, streamed)` 拿到「声音数据」再交给 `FlxG.sound.load`。
 * CNE 的这类依赖它自己改过的 lime（AudioBuffer.fromDecoder / AudioDecoder.seekable 等私有扩展），
 * FunkinCrew 的 lime 没有。这里退化成直接返回资源 key（String），交给 FlxG.sound.load 按常规路径加载；
 * streamed 参数被忽略（等价于非流式）。能听，但少了 CNE 的预解码与频谱数据。
**/
class FlxSoundData {
  public static function fromAssetKey(key:String, ?streamed:Bool = true):String {
    return key;
  }
}
