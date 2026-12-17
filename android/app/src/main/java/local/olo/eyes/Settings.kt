package local.olo.eyes

class Settings(val name: String) {
    val holographic = name != "经典" && name != "极简"
    val trail = holographic
    val fringes = holographic
    val glow = if (name == "霓虹") 2.2f else 1f
    val sheen = when(name) { "柔和" -> 0f; "复古" -> .6f; else -> .4f }
    val edges = name != "柔和"
    val glint = edges
    val fringeSpeed = if (name == "柔和") .32f else 1f
    val fringeSize = when(name) { "霓虹" -> 1.8f; "复古" -> 1.4f; else -> 1f }
}
