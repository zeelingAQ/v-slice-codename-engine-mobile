package funkin.cne;

/**
 * 由宿主（PlayState / 舞台）实现的回调集合。
 * CNE 事件与模块钩子在 V-Slice 里没有一一对应的原生行为，统一通过这里落地，
 * 好处是 CneLegacyEvents 完全不依赖 flixel，可以做纯逻辑测试。
 */
interface CneEventContext
{
  /** CNE "Camera Movement"：0 = 对手，1 = 玩家。 */
  public function focusCamera(onPlayer:Bool):Void;

  /** CNE "BPM Change" / "Time Signature Change"。 */
  public function setBpm(bpm:Float):Void;

  public function setTimeSignature(num:Int, den:Int):Void;

  /** CNE "Alt Animation Toggle"。 */
  public function setAltAnimation(enabled:Bool, charIndex:Int):Void;

  /** CNE "Change Character"。 */
  public function swapCharacter(target:String, characterId:String):Void;

  /** CNE 舞台节点的 onbeat / beatInterval 行为。 */
  public function danceProp(propName:String, beatInterval:Float):Void;

  /** 未知事件留给脚本/调试用。 */
  public function unknownEvent(name:String, values:Dynamic):Void;

  /** 歌曲开始（CNE 的 onSongStart 钩子）。 */
  public function songStart():Void;

  /** 需要按拍处理的舞台道具，interval 单位是拍，offset 是相位偏移。 */
  public function stageDanceProps():Array<{name:String, interval:Float, offset:Int}>;

  /** CNE 剧本钩子名转发（onNoteHit / onPause / onSubstateOpen ...）。 */
  public function noteHook(hook:String, strumTime:Null<Float>):Void;
}