package app.calcite3909.fightcard.tv

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Border
import androidx.tv.material3.ClickableSurfaceDefaults
import androidx.tv.material3.Surface
import androidx.tv.material3.Text
import coil3.compose.AsyncImage

/** 遙控器可選的卡片：選到時放大、白框 */
@Composable
fun FocusCard(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    shape: Shape = RoundedCornerShape(14.dp),
    container: Color = Oct.card,
    content: @Composable BoxScope.() -> Unit,
) {
    Surface(
        onClick = onClick,
        modifier = modifier,
        shape = ClickableSurfaceDefaults.shape(shape = shape),
        colors = ClickableSurfaceDefaults.colors(
            containerColor = container,
            contentColor = Oct.ink,
            focusedContainerColor = Oct.card2,
            focusedContentColor = Oct.ink,
            pressedContainerColor = Oct.card2,
            pressedContentColor = Oct.ink,
        ),
        scale = ClickableSurfaceDefaults.scale(focusedScale = 1.06f),
        border = ClickableSurfaceDefaults.border(
            focusedBorder = Border(border = BorderStroke(2.dp, Color.White), shape = shape),
        ),
        content = content,
    )
}

@Composable
fun T(
    text: String,
    size: TextUnit = 14.sp,
    color: Color = Oct.ink,
    weight: FontWeight = FontWeight.Normal,
    maxLines: Int = 1,
    modifier: Modifier = Modifier,
    align: TextAlign? = null,
) {
    Text(
        text = text,
        modifier = modifier,
        color = color,
        fontSize = size,
        fontWeight = weight,
        maxLines = maxLines,
        overflow = TextOverflow.Ellipsis,
        textAlign = align,
    )
}

private val grayscale = ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(0f) })

/** 選手頭像：ESPN 大頭照，抓不到就顯示姓名縮寫 */
@Composable
fun Headshot(fighter: Fighter, size: Dp, ring: Color = Color.Transparent, dimmed: Boolean = false) {
    Box(
        modifier = Modifier
            .size(size)
            .alpha(if (dimmed) 0.55f else 1f)
            .clip(CircleShape)
            .background(Oct.card2)
            .border(BorderStroke(if (size > 80.dp) 3.dp else 2.dp, ring), CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        T(fighter.initials, size = (size.value * 0.3f).sp, color = Oct.ink2, weight = FontWeight.Bold)
        fighter.headshotUrl?.let { url ->
            AsyncImage(
                model = url,
                contentDescription = fighter.name,
                modifier = Modifier.fillMaxSize(),
                contentScale = ContentScale.Crop,
                alignment = Alignment.TopCenter,
                colorFilter = if (dimmed) grayscale else null,
            )
        }
    }
}

/** 賽事海報當背景（模糊壓暗）；沒有海報就用深色＋紅光漸層 */
@Composable
fun Backdrop(event: FightEvent?) {
    Box(Modifier.fillMaxSize().background(Oct.bg)) {
        (event?.posterUrl ?: event?.thumbUrl)?.let {
            AsyncImage(
                model = it, contentDescription = null,
                modifier = Modifier.fillMaxSize().blur(30.dp).alpha(0.35f),
                contentScale = ContentScale.Crop,
            )
        }
        Box(
            Modifier.fillMaxSize().background(
                Brush.radialGradient(listOf(Oct.red.copy(alpha = 0.28f), Color.Transparent), radius = 1400f, center = androidx.compose.ui.geometry.Offset(0f, 0f)),
            ),
        )
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.Transparent, Oct.bg.copy(alpha = 0.9f)))))
    }
}

@Composable
fun Chip(text: String, color: Color = Oct.card2, fg: Color = Oct.ink) {
    Box(Modifier.clip(RoundedCornerShape(50)).background(color).padding(horizontal = 10.dp, vertical = 3.dp)) {
        T(text, size = 12.sp, color = fg, weight = FontWeight.Bold)
    }
}

@Composable
fun LiveDot() {
    val t = rememberInfiniteTransition(label = "live")
    val a by t.animateFloat(0.3f, 1f, infiniteRepeatable(tween(800), RepeatMode.Reverse), label = "a")
    Box(Modifier.size(10.dp).alpha(a).clip(CircleShape).background(Oct.red))
}

/** 去抽水勝率條 */
@Composable
fun OddsBar(odds: Odds, modifier: Modifier = Modifier) {
    val p = odds.redProbability.toFloat().coerceIn(0.02f, 0.98f)
    Column(modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(Modifier.fillMaxWidth().height(7.dp), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            Box(Modifier.weight(p).fillMaxSize().clip(RoundedCornerShape(50)).background(Oct.cornerRed))
            Box(Modifier.weight(1f - p).fillMaxSize().clip(RoundedCornerShape(50)).background(Oct.cornerBlue))
        }
        Row(Modifier.fillMaxWidth()) {
            T("${pct(odds.redProbability)}（${Odds.american(odds.red)}）", 12.sp, Oct.cornerRed, FontWeight.SemiBold)
            Spacer(Modifier.weight(1f))
            T("${pct(1 - odds.redProbability)}（${Odds.american(odds.blue)}）", 12.sp, Oct.cornerBlue, FontWeight.SemiBold)
        }
    }
}

fun pct(p: Double) = "${Math.round(p * 100)}%"

/** 場次卡（橫向貨架用） */
@Composable
fun BoutTile(bout: Bout, onClick: () -> Unit) {
    FocusCard(onClick = onClick, modifier = Modifier.width(260.dp).height(158.dp)) {
        Column(Modifier.fillMaxSize().padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                T(bout.subtitle.ifEmpty { "UFC" }, 11.sp, if (bout.titleFight) Oct.gold else Oct.ink2, FontWeight.SemiBold,
                    modifier = Modifier.weight(1f))
                if (bout.isLive) Chip("LIVE", Oct.red)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                TileSide(bout.red, Oct.cornerRed, bout.winner == "red", bout, Modifier.weight(1f))
                T("VS", 14.sp, Oct.ink3, FontWeight.Black)
                TileSide(bout.blue, Oct.cornerBlue, bout.winner == "blue", bout, Modifier.weight(1f))
            }
            T(
                bout.stateText, 11.sp,
                if (bout.isLive) Oct.red else if (bout.isDone) Oct.gold else Oct.ink2,
                FontWeight.Medium,
            )
        }
    }
}

@Composable
private fun TileSide(f: Fighter, corner: Color, won: Boolean, bout: Bout, modifier: Modifier) {
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Headshot(f, 56.dp, if (won) Oct.gold else corner.copy(alpha = 0.7f), bout.isDone && bout.winner != null && !won)
        T(f.name, 12.sp, weight = FontWeight.Bold, align = TextAlign.Center)
        T(f.record ?: " ", 10.sp, Oct.ink3)
    }
}

/** 一排可左右選的場次 */
@Composable
fun BoutShelf(title: String, bouts: List<Bout>, onOpen: (Bout) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        T(title, 17.sp, weight = FontWeight.Bold, modifier = Modifier.padding(start = 48.dp))
        LazyRow(
            contentPadding = PaddingValues(horizontal = 48.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(18.dp),
        ) {
            items(bouts, key = { it.id }) { b -> BoutTile(b) { onOpen(b) } }
        }
    }
}

/** 賽事卡（賽事分頁用）：有海報用海報，沒有就用主賽兩位頭像 */
@Composable
fun EventTile(event: FightEvent, onClick: () -> Unit) {
    FocusCard(onClick = onClick, modifier = Modifier.width(250.dp).height(150.dp)) {
        Box(Modifier.fillMaxSize()) {
            val poster = event.thumbUrl ?: event.posterUrl
            if (poster != null) {
                AsyncImage(model = poster, contentDescription = null, modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            } else {
                Box(Modifier.fillMaxSize().background(Brush.linearGradient(listOf(Oct.red.copy(alpha = 0.35f), Oct.card))))
                event.mainEvent?.let { m ->
                    Row(Modifier.align(Alignment.TopCenter).padding(top = 14.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Headshot(m.red, 58.dp, Oct.cornerRed.copy(alpha = 0.7f))
                        Headshot(m.blue, 58.dp, Oct.cornerBlue.copy(alpha = 0.7f))
                    }
                }
            }
            Column(
                Modifier.align(Alignment.BottomStart).fillMaxWidth()
                    .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.85f))))
                    .padding(horizontal = 10.dp, vertical = 8.dp),
            ) {
                T(event.title, 13.sp, weight = FontWeight.Bold)
                val sub = if (event.status == "post") event.mainEvent?.winnerFighter?.let { "${it.name} 勝" } else null
                T(listOfNotNull(event.displayDate, sub).joinToString(" · "), 11.sp, Oct.ink2)
            }
        }
    }
}

/** 完整戰卡的一列 */
@Composable
fun BoutRow(bout: Bout, onClick: () -> Unit) {
    FocusCard(onClick = onClick, modifier = Modifier.fillMaxWidth().height(70.dp)) {
        Row(Modifier.fillMaxSize().padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            val doneLoser = { won: Boolean -> bout.isDone && bout.winner != null && !won }
            Headshot(bout.red, 46.dp, if (bout.winner == "red") Oct.gold else Oct.cornerRed.copy(alpha = 0.7f), doneLoser(bout.winner == "red"))
            Column(Modifier.weight(1f).padding(start = 10.dp)) {
                T(bout.red.name, 15.sp, if (bout.winner == "red") Oct.gold else Oct.ink, FontWeight.Bold)
                T(bout.red.record ?: "", 11.sp, Oct.ink3)
            }
            Column(Modifier.weight(1.3f), horizontalAlignment = Alignment.CenterHorizontally) {
                T(bout.subtitle.ifEmpty { "UFC" }, 11.sp, if (bout.titleFight) Oct.gold else Oct.ink2, FontWeight.SemiBold)
                T(bout.stateText, 12.sp, if (bout.isLive) Oct.red else if (bout.isDone) Oct.ink else Oct.ink2, FontWeight.Medium,
                    align = TextAlign.Center)
                if (!bout.isDone) bout.odds?.let { T("勝率 ${pct(it.redProbability)} : ${pct(1 - it.redProbability)}", 10.sp, Oct.ink3) }
            }
            Column(Modifier.weight(1f).padding(end = 10.dp), horizontalAlignment = Alignment.End) {
                T(bout.blue.name, 15.sp, if (bout.winner == "blue") Oct.gold else Oct.ink, FontWeight.Bold)
                T(bout.blue.record ?: "", 11.sp, Oct.ink3)
            }
            Headshot(bout.blue, 46.dp, if (bout.winner == "blue") Oct.gold else Oct.cornerBlue.copy(alpha = 0.7f), doneLoser(bout.winner == "blue"))
        }
    }
}
