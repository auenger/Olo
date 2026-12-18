package local.olo.core

data class Effect(val label: String, val key: String, val ms: Int = 2500)
object Effects {
    val idle = listOf(
        Effect("萤火虫","firefly",6000),Effect("慢眨","slow_blink",2000),Effect("满足","content",3000),
        Effect("疑惑","wonder"),Effect("沉思","ponder",3500),Effect("喷嚏","sneeze",1800),
        Effect("打嗝","hiccup",2400),Effect("伸展","stretch",2600),Effect("转眼","roll_eyes",2600),
        Effect("探看","peek",3000),Effect("发抖","shiver",1200),Effect("全息漂移","glitch",1300),
        Effect("轮流眨眼","blink_game",3000),Effect("晕乎乎","dizzy",2600),Effect("弹跳","boing",1400),
        Effect("哈欠","yawn",2400),Effect("白日梦","daydream",5000),Effect("回眸","double_take",1800),
        Effect("吃惊","startled",900)
    )
    val expressions = listOf(
        Effect("开心","happy"),Effect("好奇","curious"),Effect("惊讶","surprised"),Effect("眨单眼","wink",650),
        Effect("难过","sad"),Effect("竖起耳朵","perk",900),Effect("应声醒来","wake",1500),Effect("点头","nod"),
        Effect("摇头","shake_head"),Effect("移开视线","look_away"),Effect("正视","looking"),
        Effect("看桌面","looking_down"),Effect("寻找屏幕","searching"),Effect("看屏幕","looking_screen"),
        Effect("看左侧屏幕","looking_screen_left"),Effect("看右侧屏幕","looking_screen_right"),
        Effect("初醒","hatch",4500),Effect("被摸摸","petted"),Effect("挥手回应","wave_back"),
        Effect("嘘","shh"),Effect("比心回应","love"),Effect("庆祝","celebrate")
    )
    val states = listOf(Effect("提醒","alert"),Effect("聆听","listening"),Effect("收音状态","hearing"),
        Effect("思考状态","thinking"),Effect("说话状态","speaking"),Effect("打盹","dozing"))
    val weather = listOf("晴天","晴朗夜空","多云","下雨","下雪","微风","雾","雷雨（无白闪）",
        "生日彩纸","新年彩纸","柔光烟花","圣诞雪","万圣节","爱心","倒计时环","思考彗星","隐私提示",
        "提醒提示","专注提示","Agent 等待提示","音乐节奏").zip(
        "clear night cloudy rain snow wind fog storm birthday newyear fireworks christmas halloween valentine timer thinking privacy reminder focus agent music".split(" ")
    ) { name,key -> Effect(name,key,4500) }
    val randomPool = idle + expressions + weather.take(14)
    private val all = (randomPool + states + weather).associateBy { it.label }
    private val aliases = mapOf("挥手" to "挥手回应","比心" to "比心回应","夜空" to "晴朗夜空","烟花" to "柔光烟花","生日" to "生日彩纸")
    val names = all.keys + aliases.keys
    fun find(name: String) = all[aliases[name] ?: name]
}

class ShuffleBag {
    private val bag = mutableListOf<Effect>()
    private var last: Effect? = null
    fun next(): Effect {
        if (bag.isEmpty()) {
            bag.addAll(Effects.randomPool.shuffled())
            if (bag.last() == last) bag.add(0,bag.removeAt(bag.lastIndex))
        }
        return bag.removeAt(bag.lastIndex).also { last = it }
    }
}

data class Timer(val duration: Int, val start: Long) {
    init { require(duration in 1..86400) }
    fun remaining(now: Long) = (duration * 1000L + start - now).coerceIn(0L, duration * 1000L)
    fun label(now: Long): String {
        val n = (remaining(now) + 999) / 1000
        return (if(n >= 3600) "${n/3600}:" else "") +
            (n/60%60).toString().padStart(2,'0') + ":" + (n%60).toString().padStart(2,'0')
    }
}
