package funkin.modding.events;

/**
 * 真实引擎里这些事件类全在同一份 ScriptEvent.hx 里，
 * 不是一人一个文件；桩必须保持同样的布局，否则导入方式会被带偏。
 */
class ScriptEvent
{
  public function new() {}
}

class NoteScriptEvent extends ScriptEvent
{
  public var note(default, null):Dynamic;
}

class HitNoteScriptEvent extends NoteScriptEvent {}

class HoldNoteScriptEvent extends NoteScriptEvent {}

class GhostMissNoteScriptEvent extends ScriptEvent {}

class SongEventScriptEvent extends ScriptEvent
{
  public var eventData(default, null):Dynamic;
}

class SongTimeScriptEvent extends ScriptEvent
{
  public var beat(default, null):Int;
  public var step(default, null):Int;
}

class PauseScriptEvent extends ScriptEvent {}

class SubStateScriptEvent extends ScriptEvent {}
