package funkin.cne;

import funkin.modding.module.Module;
// 这些事件类不是独立文件，全部声明在 ScriptEvent.hx 里，导入该模块即全部可见。
import funkin.modding.events.ScriptEvent;

/**
 * CNE 兼容模块。
 *
 * 职责边界：
 *   - 只做「事件翻译 + 转发」，不自己驱动渲染、不改 PlayState 内部状态；
 *   - 真正的行为由宿主实现 CneEventContext 后注入（见 CneEventContext.hx）；
 *   - 没注入 context 时模块保持静默，不会影响原版 V-Slice 行为。
 *
 * 这样 CNE 的能力是以 V-Slice 的 Module 身份接入的，而不是再起一个引擎实例。
 */
class CneCompatModule extends Module
{
  public static final MODULE_ID:String = "CNE_COMPAT";

  /** 宿主注入的行为实现。 */
  public var context:Null<CneEventContext> = null;

  /** 关掉后所有钩子空转，便于做 A/B 对照。 */
  public var enabled:Bool = true;

  public function new()
  {
    super(MODULE_ID, 900);
  }

  override function onSongStart(event:ScriptEvent):Void
  {
    if (!enabled || context == null) return;
    context.songStart();
  }

  override function onSongEvent(event:SongEventScriptEvent):Void
  {
    if (!enabled || context == null || event.eventData == null) return;

    var kind:String = event.eventData.eventKind;
    var value:Dynamic = event.eventData.value;
    CneLegacyEvents.apply(kind, value, context);
  }

  override function onBeatHit(event:SongTimeScriptEvent):Void
  {
    if (!enabled || context == null) return;

    // CNE 舞台的 onbeat 节点：beatInterval 由舞台数据给出，宿主按 beat 派发
    var stageProps:Array<Dynamic> = context.stageDanceProps();
    if (stageProps == null) return;

    for (prop in stageProps)
    {
      if (prop == null) continue;
      var name:String = prop.name;
      var interval:Float = prop.interval;
      var offset:Int = prop.offset;
      if (CneLegacyEvents.shouldDance(event.beat, interval, offset)) context.danceProp(name, interval);
    }
  }

  override function onNoteHit(event:HitNoteScriptEvent):Void
  {
    if (!enabled || context == null) return;
    context.noteHook("onNoteHit", event.note == null ? null : event.note.strumTime);
  }

  override function onNoteMiss(event:NoteScriptEvent):Void
  {
    if (!enabled || context == null) return;
    context.noteHook("onNoteMiss", event.note == null ? null : event.note.strumTime);
  }

  override function onNoteHoldDrop(event:funkin.modding.events.HoldNoteScriptEvent):Void
  {
    if (!enabled || context == null) return;
    context.noteHook("onNoteHoldDrop", event.note == null ? null : event.note.strumTime);
  }

  override function onPause(event:PauseScriptEvent):Void
  {
    if (!enabled || context == null) return;
    context.noteHook("onPause", null);
  }

  override function onResume(event:ScriptEvent):Void
  {
    if (!enabled || context == null) return;
    context.noteHook("onResume", null);
  }

  override function onGameOver(event:ScriptEvent):Void
  {
    if (!enabled || context == null) return;
    context.noteHook("onGameOver", null);
  }

  override function onSubStateOpenEnd(event:SubStateScriptEvent):Void
  {
    if (!enabled || context == null) return;
    context.noteHook("onSubstateOpen", null);
  }
}