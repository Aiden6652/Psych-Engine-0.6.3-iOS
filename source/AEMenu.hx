package;

/**
 * [AE-iOS] AE 主菜单还原器（数据驱动 + iOS 安全纹理）
 *
 * 数据来源（全部走 mods 感知的 Paths.*，裸引擎下从 iPad 外部资源读取）：
 *   data/menuData.json            菜单开关（useOldMenu / 各页可用标记）
 *   data/menuPositions.json       封面图层坐标（17 个 key）
 *   data/freeplayClockValues.json freeplay 电子钟数值（每首歌 6 位）
 *
 * 素材来源（AE 真实资源）：
 *   images/menus/mainmenu/layer1~6.png   背景分层
 *   images/menus/mainmenu/lightRays.png  光束（图集，8192 原图 → iOS 超限，自动跳过）
 *   images/menus/mainmenu/floatingBf     BF 浮动立绘（图集）
 *   images/menus/mainmenu/bubbles        气泡（图集，46 帧）
 *   videos/water.mp4                     封面水面
 *
 * ## iOS 纹理上限保护（关键）
 * AE 是按桌面 4K 设计的，多个原图超出 iOS GPU 纹理上限（通常 4096）：
 *   lightRays 8192x8192、bubbles 4096x4096、layer5 4096x4096
 * 直接加载 → 纹理创建失败 / 崩溃。处理策略分两类：
 *   - 静态图（layer1~6）：运行时降采样到 <= MAX_TEX 再生成 FlxGraphic
 *   - 图集（lightRays/bubbles/floatingBf）：帧坐标绑定原图尺寸，无法降采样，
 *     超限则直接跳过（不崩，只是少一层视觉）
 * 若需要完整光束/气泡，请用 iPad 安全版资源包（原图缩放 + XML 坐标同步缩放）。
 *
 * 任何数据/素材缺失、任何异常都静默降级到 PE 默认菜单，绝不抛异常、绝不阻塞启动。
 */
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxAtlasFrames;
import openfl.display.BitmapData;
import openfl.geom.Matrix;
import haxe.Json;
import MainMenuState;

class AEMenu
{
	/** 静态图降采样上限。iOS GPU 纹理上限通常 4096，取 2048 留余量。 */
	public static var MAX_TEX:Int = 2048;
	/** 图集纹理硬上限。超过则不加载该图集（避免崩溃）。 */
	public static var MAX_ATLAS:Int = 4096;

	public static var menuData:Dynamic = null;
	public static var menuPos:Dynamic = null;
	public static var clockValues:Dynamic = null;

	static var loaded:Bool = false;
	static var texCache:Map<String, FlxGraphic> = new Map<String, FlxGraphic>();

	// ---------------------------------------------------------------- 数据

	/** 加载菜单配方（只执行一次）。任何失败静默忽略。 */
	public static function tryLoad():Void
	{
		if (loaded) return;
		loaded = true;
		try
		{
			menuData    = readJson('data/menuData.json');
			menuPos     = readJson('data/menuPositions.json');
			clockValues = readJson('data/freeplayClockValues.json');
		}
		catch (e:Dynamic) {}
	}

	static function readJson(key:String):Dynamic
	{
		try
		{
			var s:String = Paths.getTextFromFile(key);
			if (s != null && s.length > 2) return Json.parse(s);
		}
		catch (e:Dynamic) {}
		return null;
	}

	/** 是否启用 AE 菜单。数据缺失或 useOldMenu=true → false（走 PE 默认）。 */
	public static function useAE():Bool
	{
		tryLoad();
		if (menuData == null) return false;
		if (menuData.useOldMenu == true) return false;
		return true;
	}

	// ------------------------------------------------------------ 安全纹理

	/**
	 * 加载静态图并按需降采样到 MAX_TEX 以内。
	 * 返回 null 表示素材不存在或加载失败（调用方静默跳过）。
	 */
	public static function safeImage(name:String, ?maxSize:Int):FlxGraphic
	{
		if (maxSize == null) maxSize = MAX_TEX;
		var key:String = name + '@' + maxSize;
		if (texCache.exists(key)) return texCache.get(key);

		try
		{
			var g:FlxGraphic = Paths.image(name);
			if (g == null) return null;
			var bd:BitmapData = g.bitmap;
			if (bd == null) return null;

			if (bd.width <= maxSize && bd.height <= maxSize)
			{
				texCache.set(key, g);
				return g;
			}

			var sc:Float = maxSize / Math.max(bd.width, bd.height);
			var nw:Int = Std.int(bd.width * sc);
			var nh:Int = Std.int(bd.height * sc);
			if (nw < 2 || nh < 2 || sc <= 0 || sc != sc) return null;

			var small:BitmapData = new BitmapData(nw, nh, true, 0);
			var m:Matrix = new Matrix();
			m.scale(sc, sc);
			small.draw(bd, m, null, null, null, true);

			var ng:FlxGraphic = FlxGraphic.fromBitmapData(small);
			if (ng != null) texCache.set(key, ng);
			return ng;
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}

	/** 加载 Sparrow 图集；超过 MAX_ATLAS 则跳过（无法安全降采样图集）。 */
	public static function safeAtlas(name:String):FlxAtlasFrames
	{
		try
		{
			var f:FlxAtlasFrames = Paths.getSparrowAtlas(name);
			if (f == null) return null;
			var bd:BitmapData = f.parent.bitmap;
			if (bd != null && (bd.width > MAX_ATLAS || bd.height > MAX_ATLAS))
			{
				trace('[AE-iOS] atlas too big for iOS, skip: ' + name + ' (' + bd.width + 'x' + bd.height + ')');
				return null;
			}
			return f;
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}

	// ------------------------------------------------------------ 主菜单

	/**
	 * 在 MainMenuState 上叠加 AE 主菜单视觉（背景层在菜单项之下）。
	 * 目前恢复：背景分层 + 光束 + 气泡 + BF 浮动立绘。
	 */
	public static function applyMainMenu(state:MainMenuState):Void
	{
		if (!useAE()) return;

		try
		{
			// 关掉 PE 默认品红底
			if (state.magenta != null) state.magenta.visible = false;

			var anchor:Int = anchorIndex(state);

			// 1) 背景分层 layer1~6（静态图，自动降采样）
			for (i in 1...7)
				insertLayer(state, anchor, 'menus/mainmenu/layer' + i, 1.0);

			// 2) 光束（图集；8192 原图在 iOS 上会被 safeAtlas 跳过）
			insertAnimated(state, anchor, 'menus/mainmenu/lightRays', 'LightRays', 12, 0.55);

			// 3) 气泡
			insertAnimated(state, anchor, 'menus/mainmenu/bubbles', 'Symbol 29', 24, 0.7);

			// 4) BF 浮动立绘
			insertAnimated(state, anchor, 'menus/mainmenu/floatingBf', 'BfFloat', 12, 0.55);
		}
		catch (e:Dynamic)
		{
			trace('[AE-iOS] AEMenu.applyMainMenu failed: ' + e);
		}
	}

	/** menuItems 在 members 中的位置（背景层插到它之前）。 */
	static function anchorIndex(state:MainMenuState):Int
	{
		try
		{
			if (state.menuItems != null)
			{
				var i:Int = state.members.indexOf(state.menuItems);
				if (i >= 0) return i;
			}
		}
		catch (e:Dynamic) {}
		return -1;
	}

	/** 插入一个铺满屏幕的静态层。 */
	static function insertLayer(state:MainMenuState, anchor:Int, name:String, alpha:Float):Void
	{
		try
		{
			var g:FlxGraphic = safeImage(name);
			if (g == null) return;

			var spr:FlxSprite = new FlxSprite();
			spr.loadGraphic(g);
			fitFull(spr);
			spr.alpha = alpha;
			spr.antialiasing = ClientPrefs.globalAntialiasing;
			spr.scrollFactor.set(0, 0);
			push(state, anchor, spr);
		}
		catch (e:Dynamic) {}
	}

	/** 插入一个铺满屏幕的动画层（按前缀循环播放）。 */
	static function insertAnimated(state:MainMenuState, anchor:Int, name:String, prefix:String, fps:Int, alpha:Float):Void
	{
		try
		{
			var frames:FlxAtlasFrames = safeAtlas(name);
			if (frames == null) return;

			var spr:FlxSprite = new FlxSprite();
			spr.frames = frames;
			spr.animation.addByPrefix('idle', prefix, fps, true);
			if (spr.animation.getByName('idle') == null) return;
			spr.animation.play('idle');
			fitFull(spr);
			spr.alpha = alpha;
			spr.antialiasing = ClientPrefs.globalAntialiasing;
			spr.scrollFactor.set(0, 0);
			push(state, anchor, spr);
		}
		catch (e:Dynamic) {}
	}

	/** 等比放大铺满屏幕并居中。 */
	static function fitFull(spr:FlxSprite):Void
	{
		try
		{
			if (spr.width <= 0 || spr.height <= 0) return;
			var sc:Float = Math.max(FlxG.width / spr.width, FlxG.height / spr.height);
			if (sc > 0 && sc == sc)
			{
				spr.scale.set(sc, sc);
				spr.updateHitbox();
			}
			spr.setPosition((FlxG.width - spr.width) / 2, (FlxG.height - spr.height) / 2);
		}
		catch (e:Dynamic) {}
	}

	static function push(state:MainMenuState, anchor:Int, spr:FlxSprite):Void
	{
		try
		{
			if (anchor >= 0 && anchor <= state.members.length)
				state.insert(anchor, spr);
			else
				state.add(spr);
		}
		catch (e:Dynamic)
		{
			state.add(spr);
		}
	}

	// ---------------------------------------------------------- 电子钟数据

	/**
	 * 取某首歌的电子钟 6 位数值。
	 * 返回 [desired0..desired5]，失败返回 null。
	 * freeplayClockValues.json 结构：{ "song0": [{"desired":1,"target":4}, ... x6], ... }
	 */
	public static function clockDigits(songIndex:Int):Array<Int>
	{
		tryLoad();
		if (clockValues == null) return null;
		try
		{
			var key:String = 'song' + songIndex;
			var arr:Array<Dynamic> = Reflect.field(clockValues, key);
			if (arr == null || arr.length < 1) return null;

			var out:Array<Int> = [];
			for (i in 0...6)
			{
				var d:Dynamic = (i < arr.length) ? arr[i] : arr[arr.length - 1];
				var v:Int = Std.int(Reflect.field(d, 'desired'));
				if (v < 0) v = 0;
				if (v > 9) v = 9;
				out.push(v);
			}
			return out;
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}
}
