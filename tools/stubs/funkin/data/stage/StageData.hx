package funkin.data.stage;

typedef StageDataProp =
{
  @:optional var name:String;
  var assetPath:String;
  var position:Array<Float>;
  @:optional var zIndex:Int;
  @:optional var scroll:Array<Float>;
  @:optional var scale:haxe.ds.Either<Float, Array<Float>>;
}

typedef StageDataCharacter =
{
  @:optional var zIndex:Int;
  @:optional var position:Array<Float>;
  @:optional var scale:Float;
  @:optional var cameraOffsets:Array<Float>;
  @:optional var scroll:Array<Float>;
}

class StageData
{
  public var version:String;
  public var name:String = 'Unknown';
  public var props:Array<StageDataProp> = [];
  public var cameraZoom:Null<Float>;

  public function new() {}
}
