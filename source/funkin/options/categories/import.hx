#if !macro
package funkin.options.categories;

// [mig] 原 CNE 的目录级注入（选项菜单的分类树），拆分时被覆盖过，这里补回
import funkin.options.TreeMenu;
import funkin.options.TreeMenuScreen;
import funkin.options.type.*;

// [mig] CNE 的全局注入，原在 funkin/import.hx；按目录分发，避免与 V-Slice 的 funkin/import.hx 冲突
import funkin.backend.assets.Paths;
import funkin.backend.MusicBeatState;
import funkin.backend.MusicBeatSubstate;
import funkin.backend.MusicBeatGroup;
import funkin.backend.FunkinSprite;
import funkin.backend.utils.*;
import funkin.backend.utils.TranslationUtil as TU;
import funkin.backend.system.Logs;
import funkin.backend.scripting.EventManager;

import openfl.utils.Assets;

import flixel.FlxSprite;
import flixel.FlxG;
import flixel.FlxBasic;
import flixel.FlxCamera;
import flixel.FlxObject;
import flixel.math.FlxMath;
import flixel.tweens.FlxEase;
import flixel.util.FlxDestroyUtil;

import funkin.backend.system.Flags;
import funkin.Types;

import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup;

using StringTools;
using funkin.backend.utils.CoolUtil;

#if CNE_GAME
import funkin.game.PlayState;
import funkin.backend.system.Main;
import funkin.options.Options;
import funkin.menus.ui.Alphabet;
#end
#end
