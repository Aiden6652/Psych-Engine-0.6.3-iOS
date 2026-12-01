package;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.effects.FlxFlicker;
import lime.app.Application;
import flixel.addons.transition.FlxTransitionableState;
import flixel.tweens.FlxTween;
import flixel.util.FlxTimer;

class CrashState extends MusicBeatState
{
	override function create()
	{
		super.create();

		// [AE-iOS] AE 资源包没有 crash.png，loadGraphic(null) 在部分机型会二次崩溃。
		// 用纯色背景兜底，保证崩溃界面本身能出来、日志能写出去。
		var bg:FlxSprite = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
		var crashImg = Paths.image('crash');
		if (crashImg != null) bg.loadGraphic(crashImg);
		add(bg);

		var msg:String = SUtil.errMsg;
		if (msg == null) msg = 'unknown error';
		var errorMessage:FlxText = new FlxText(12, FlxG.height - 44, 0, msg, 12);
		errorMessage.scrollFactor.set();
		errorMessage.setFormat("VCR OSD Mono", 16, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		errorMessage.antialiasing = ClientPrefs.globalAntialiasing;
		add(errorMessage);

	}

	override function update(elapsed:Float)
	{
		
		super.update(elapsed);
	}
}
