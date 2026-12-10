package;

import funkin.cne.CneCompatModule;
import funkin.cne.CneEventContext;
import funkin.cne.CneStageBinder;
import funkin.data.stage.StageData;

/**
 * 类型检查入口：实例化引擎侧模块，确保签名与 V-Slice 的 Module/StageData 对齐。
 */
class CneCheck
{
  static function main():Void
  {
    var module = new CneCompatModule();
    if (module.moduleId != CneCompatModule.MODULE_ID) throw "module id mismatch";

    var stage = new StageData();
    stage.cameraZoom = 0.8;
    if (CneStageBinder.getPositionBasis(stage) != CneStageBinder.BASIS_VSLICE) throw "default basis should be vslice";
    if (CneStageBinder.resolveCameraZoom(stage) != 0.8) throw "zoom passthrough failed";

    var start = CneStageBinder.getCameraStart(stage);
    if (start[0] != 0 || start[1] != 0) throw "camera start fallback failed";

    Sys.println("CneCheck OK");
  }
}
