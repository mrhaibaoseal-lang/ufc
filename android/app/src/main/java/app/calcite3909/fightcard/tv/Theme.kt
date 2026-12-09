package app.calcite3909.fightcard.tv

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.TextUnit
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.darkColorScheme

/** 跟 iOS 版同一套設計：固定深色，品牌紅只給直播與主要按鈕，金色給冠軍與勝方。 */
object Oct {
    val bg = Color(0xFF0B0B0D)
    val card = Color(0xFF16161A)
    val card2 = Color(0xFF202026)
    val red = Color(0xFFE10600)
    val cornerRed = Color(0xFFFF5A5F)
    val cornerBlue = Color(0xFF4C8DFF)
    val gold = Color(0xFFD4AF37)
    val twitch = Color(0xFF9146FF)
    val ink = Color.White
    val ink2 = Color.White.copy(alpha = 0.64f)
    val ink3 = Color.White.copy(alpha = 0.42f)

    fun heavy(size: TextUnit) = TextStyle(fontSize = size, fontWeight = FontWeight.Black, letterSpacing = TextUnit.Unspecified)
}

@Composable
fun FightCardTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = darkColorScheme(
            primary = Oct.red,
            background = Oct.bg,
            surface = Oct.card,
            onSurface = Oct.ink,
            onBackground = Oct.ink,
        ),
        content = content,
    )
}
