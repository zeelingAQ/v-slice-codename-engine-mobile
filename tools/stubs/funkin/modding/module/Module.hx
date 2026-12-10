package funkin.modding.module;

import funkin.modding.events.ScriptEvent;

class Module
{
  public var active(default, set):Bool = true;
  public var moduleId(default, null):String;
  public var priority(default, set):Int = 1000;

  public function new(moduleId:String, priority:Int = 1000, ?params:Dynamic)
  {
    this.moduleId = moduleId;
    this.priority = priority;
  }

  function set_active(value:Bool):Bool return this.active = value;
  function set_priority(value:Int):Int return this.priority = value;

  public function onSongStart(event:ScriptEvent):Void {}
  public function onSongEvent(event:SongEventScriptEvent):Void {}
  public function onBeatHit(event:SongTimeScriptEvent):Void {}
  public function onNoteHit(event:HitNoteScriptEvent):Void {}
  public function onNoteMiss(event:NoteScriptEvent):Void {}
  public function onNoteHoldDrop(event:HoldNoteScriptEvent):Void {}
  public function onPause(event:PauseScriptEvent):Void {}
  public function onResume(event:ScriptEvent):Void {}
  public function onGameOver(event:ScriptEvent):Void {}
  public function onSubStateOpenEnd(event:SubStateScriptEvent):Void {}
}
