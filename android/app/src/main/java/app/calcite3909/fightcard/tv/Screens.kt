package app.calcite3909.fightcard.tv

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import java.time.Instant

// MARK: - 首頁

@Composable
fun HomeScreen(state: UiState, onOpenBout: (Bout, FightEvent) -> Unit, onUpdate: () -> Unit, onRetry: () -> Unit) {
    val ev = state.nextEvent
    if (ev == null) {
        EmptyState(state.loading, state.offline, onRetry)
        return
    }
    LazyColumn(
        contentPadding = PaddingValues(bottom = 40.dp),
        verticalArrangement = Arrangement.spacedBy(22.dp),
    ) {
        state.update?.let { u -> item(key = "update") { UpdateBanner(u, onUpdate) } }
        item(key = "hero") { Hero(ev) }
        item(key = "broadcast") { BroadcastRow(ev, state.twitch, state.offline) }
        ev.segments.forEach { (key, bouts) ->
            item(key = "seg-$key") {
                val t = bouts.mapNotNull { it.scheduledAt }.minOrNull()?.let { "　${TW.time(it)}" } ?: ""
                BoutShelf(SegmentName.text(key) + t, bouts) { onOpenBout(it, ev) }
            }
        }
    }
}

@Composable
fun EmptyState(loading: Boolean, offline: Boolean, onRetry: () -> Unit) {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        if (loading) {
            T("載入賽事中…", 20.sp, Oct.ink2)
        } else {
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
                T(if (offline) "連不上資料伺服器" else "目前沒有已公布的賽事", 22.sp, weight = FontWeight.Bold)
                FocusCard(onClick = onRetry, container = Oct.red) {
                    T("重新整理", 15.sp, weight = FontWeight.Bold, modifier = Modifier.padding(horizontal = 22.dp, vertical = 10.dp))
                }
            }
        }
    }
}

@Composable
private fun UpdateBanner(u: UpdateInfo, onUpdate: () -> Unit) {
    FocusCard(onClick = { if (!u.downloading) onUpdate() }, container = Oct.card, modifier = Modifier.padding(horizontal = 48.dp).fillMaxWidth()) {
        Row(Modifier.padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Chip("新版本", Oct.red)
            Spacer(Modifier.width(12.dp))
            val text = when {
                u.downloading -> "正在下載 ${u.versionName}…"
                u.failed -> "下載失敗，按一下重試（${u.versionName}）"
                else -> "有新版 ${u.versionName}（目前 ${BuildConfig.VERSION_NAME}），按一下更新"
            }
            T(text, 14.sp, weight = FontWeight.SemiBold)
            u.notes?.let { Spacer(Modifier.width(12.dp)); T(it, 12.sp, Oct.ink2) }
        }
    }
}

@Composable
private fun Hero(ev: FightEvent) {
    Row(Modifier.padding(horizontal = 48.dp).fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            when {
                ev.liveBout != null || ev.status == "in" -> Row(verticalAlignment = Alignment.CenterVertically) {
                    LiveDot(); Spacer(Modifier.width(8.dp)); T("比賽進行中", 14.sp, Oct.red, FontWeight.Black)
                }
                ev.status == "post" -> Chip("賽事已結束")
                else -> Chip("下一場賽事", Oct.red)
            }
            T(ev.title, 32.sp, weight = FontWeight.Black, maxLines = 2)
            ev.venue?.text?.takeIf { it.isNotBlank() }?.let { T("📍 $it", 13.sp, Oct.ink2) }
            Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                ev.startAt?.let { TimeBlock("早場開打", it) }
                ev.mainCardAt?.let { TimeBlock("主卡開打", it) }
            }
            Spacer(Modifier.height(4.dp))
            HeroCenter(ev)
        }
        ev.mainEvent?.let { FaceOff(it, Modifier.width(380.dp)) }
    }
}

@Composable
private fun TimeBlock(label: String, at: Instant) {
    Column {
        T(label, 11.sp, Oct.ink3)
        T(TW.time(at), 16.sp, weight = FontWeight.Bold)
    }
}

@Composable
private fun HeroCenter(ev: FightEvent) {
    val live = ev.liveBout
    val main = ev.mainEvent
    when {
        live != null -> Column {
            T("正在打", 11.sp, Oct.ink3)
            T("${live.red.name}  vs  ${live.blue.name}", 20.sp, weight = FontWeight.Black)
            T(live.stateText, 16.sp, Oct.red, FontWeight.Bold)
        }
        ev.status != "post" -> {
            val now by produceState(Instant.now()) { while (true) { delay(1000); value = Instant.now() } }
            val target = listOfNotNull(ev.startAt?.let { "早場開打" to it }, ev.mainCardAt?.let { "主卡開打" to it })
                .firstOrNull { it.second > now }
            if (target == null) {
                T("即將開打", 30.sp, Oct.red, FontWeight.Black)
            } else {
                val t = target.second.epochSecond - now.epochSecond
                Column {
                    T("距離${target.first}", 11.sp, Oct.ink3)
                    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        if (t >= 86400) CountUnit(t / 86400, "天")
                        CountUnit(t % 86400 / 3600, "時")
                        CountUnit(t % 3600 / 60, "分")
                        CountUnit(t % 60, "秒")
                    }
                }
            }
        }
        main != null && main.isDone -> Column {
            T("主賽結果", 11.sp, Oct.ink3)
            T(main.stateText, 18.sp, Oct.gold, FontWeight.Bold, maxLines = 2)
        }
    }
}

@Composable
private fun CountUnit(v: Long, unit: String) {
    Row(verticalAlignment = Alignment.Bottom) {
        T("%02d".format(v), 46.sp, weight = FontWeight.Black)
        T(unit, 14.sp, Oct.ink2, FontWeight.SemiBold, modifier = Modifier.padding(start = 3.dp, bottom = 9.dp))
    }
}

/** 主賽對決 */
@Composable
fun FaceOff(b: Bout, modifier: Modifier = Modifier, big: Boolean = false) {
    val head = if (big) 150.dp else 110.dp
    Column(
        modifier.clip(RoundedCornerShape(18.dp)).background(Oct.card.copy(alpha = 0.85f)).padding(16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (!big) T(if (b.titleFight) "主賽 · 冠軍戰" else "主賽", 13.sp, if (b.titleFight) Oct.gold else Oct.ink2, FontWeight.Black)
        Row(verticalAlignment = Alignment.Top) {
            FaceSide(b.red, Oct.cornerRed, b.winner == "red", b, head, Modifier.weight(1f))
            T("VS", if (big) 30.sp else 24.sp, Oct.ink3, FontWeight.Black, modifier = Modifier.padding(top = head / 2 - 14.dp))
            FaceSide(b.blue, Oct.cornerBlue, b.winner == "blue", b, head, Modifier.weight(1f))
        }
        if (!big) WeightClass.zh(b.weightClass)?.let { w -> T(w + (b.rounds?.let { " · $it 回合" } ?: ""), 12.sp, Oct.ink2) }
        if (!b.isDone) b.odds?.let { OddsBar(it, Modifier.fillMaxWidth(if (big) 0.7f else 1f)) }
    }
}

@Composable
private fun FaceSide(f: Fighter, corner: Color, won: Boolean, b: Bout, size: androidx.compose.ui.unit.Dp, modifier: Modifier) {
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
        Headshot(f, size, if (won) Oct.gold else corner, b.isDone && b.winner != null && !won)
        T(f.name, if (size > 120.dp) 22.sp else 17.sp, if (won) Oct.gold else Oct.ink, FontWeight.Black, maxLines = 2, align = TextAlign.Center)
        f.record?.let { T(it, 13.sp, Oct.ink2) }
        if (won) Chip("勝", Oct.gold, Color.Black)
    }
}

// MARK: - 轉播資訊

@Composable
private fun BroadcastRow(ev: FightEvent, twitch: TwitchStatus?, offline: Boolean) {
    val ctx = LocalContext.current
    Row(Modifier.padding(horizontal = 48.dp).fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        FocusCard(onClick = { openTwitch(ctx) }, modifier = Modifier.width(460.dp).height(78.dp)) {
            Row(Modifier.fillMaxSize().padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(48.dp).clip(CircleShape).background(Oct.twitch), contentAlignment = Alignment.Center) {
                    T("▶", 20.sp, weight = FontWeight.Black)
                }
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        T("緯來體育 · Twitch", 16.sp, weight = FontWeight.Bold)
                        if (twitch?.isLiveNow == true) { Spacer(Modifier.width(8.dp)); Chip("直播中", Oct.red) }
                    }
                    val line = when {
                        twitch?.isLiveNow == true -> twitch?.streamTitle ?: "正在直播"
                        ev.isInLiveWindow() -> "轉播時段，等待直播訊號"
                        ev.status == "post" -> "賽事已結束，可到 Twitch 看回放"
                        else -> "尚未開播 · ${ev.displayDate} 起轉播"
                    }
                    T(line, 12.sp, Oct.ink2)
                }
            }
        }
        Spacer(Modifier.width(24.dp))
        Column {
            T("🕒 台灣時間", 12.sp, Oct.ink2, FontWeight.SemiBold)
            T(ev.displayDate, 16.sp, weight = FontWeight.Bold)
            if (offline) T("離線中，顯示上次下載的資料", 11.sp, Oct.gold)
        }
    }
}

/** 開 Twitch：有裝 Twitch App 就直接開頻道，沒有就提示 */
private fun openTwitch(ctx: Context) {
    val tries = listOf(
        Intent(Intent.ACTION_VIEW, Uri.parse("twitch://stream/vlsportofficial1")),
        Intent(Intent.ACTION_VIEW, Uri.parse("https://www.twitch.tv/vlsportofficial1")),
    )
    for (i in tries) {
        try {
            ctx.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); return
        } catch (_: ActivityNotFoundException) {
        } catch (_: SecurityException) {
        }
    }
    Toast.makeText(ctx, "請先安裝 Twitch App，再搜尋頻道 vlsportofficial1（緯來體育）", Toast.LENGTH_LONG).show()
}

// MARK: - 完整戰卡

@Composable
fun EventCardScreen(ev: FightEvent?, onOpenBout: (Bout, FightEvent) -> Unit, showHeader: Boolean = true, focusFirst: Boolean = false) {
    if (ev == null) { EmptyState(false, false) {}; return }
    val first = remember(ev.id) { FocusRequester() }
    if (focusFirst) LaunchedEffect(ev.id) { delay(150); runCatching { first.requestFocus() } }
    LazyColumn(
        contentPadding = PaddingValues(start = 48.dp, end = 48.dp, bottom = 40.dp, top = 6.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        if (showHeader) item(key = "head") {
            Column(Modifier.padding(bottom = 6.dp)) {
                T(ev.title, 26.sp, weight = FontWeight.Black)
                T(listOfNotNull(ev.displayDate, ev.venue?.text?.takeIf { it.isNotBlank() }).joinToString(" · "), 13.sp, Oct.ink2)
            }
        }
        ev.segments.forEachIndexed { si, (key, bouts) ->
            item(key = "h-$key") {
                val t = bouts.mapNotNull { it.scheduledAt }.minOrNull()?.let { "　${TW.time(it)}" } ?: ""
                T(SegmentName.text(key) + t, 16.sp, weight = FontWeight.Bold, modifier = Modifier.padding(top = 8.dp))
            }
            items(bouts, key = { it.id }) { b ->
                val m = if (si == 0 && b.id == bouts.first().id) Modifier.focusRequester(first) else Modifier
                Box(m) { BoutRow(b) { onOpenBout(b, ev) } }
            }
        }
    }
}

// MARK: - 賽事

@Composable
fun EventsScreen(state: UiState, onOpenEvent: (FightEvent) -> Unit) {
    LazyColumn(contentPadding = PaddingValues(bottom = 40.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
        item(key = "up") { EventShelf("即將到來", state.upcoming, onOpenEvent) }
        item(key = "recent") { EventShelf("最近結果", state.recent, onOpenEvent) }
    }
}

@Composable
private fun EventShelf(title: String, events: List<FightEvent>, onOpen: (FightEvent) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        T(title, 17.sp, weight = FontWeight.Bold, modifier = Modifier.padding(start = 48.dp))
        if (events.isEmpty()) {
            T("資料載入中或暫無賽事", 13.sp, Oct.ink3, modifier = Modifier.padding(start = 48.dp))
        } else {
            LazyRow(contentPadding = PaddingValues(horizontal = 48.dp, vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                items(events, key = { it.id }) { e -> EventTile(e) { onOpen(e) } }
            }
        }
    }
}

// MARK: - 單場詳情

@Composable
fun BoutDetailScreen(b: Bout, ev: FightEvent) {
    Column(
        Modifier.fillMaxSize().padding(horizontal = 60.dp, vertical = 30.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        T(ev.title, 14.sp, Oct.ink2)
        T(b.subtitle.ifEmpty { "UFC" }, 18.sp, if (b.titleFight) Oct.gold else Oct.ink, FontWeight.Black)
        FaceOff(b, Modifier.width(640.dp), big = true)
        T(
            b.stateText, 18.sp,
            if (b.isLive) Oct.red else if (b.isDone) Oct.gold else Oct.ink,
            FontWeight.Bold, maxLines = 2, align = TextAlign.Center,
        )
        val info = listOfNotNull(
            SegmentName.text(b.segment),
            b.scheduledAt?.let { "預計 ${TW.time(it)}" },
            listOfNotNull(b.red.country, b.blue.country).takeIf { it.size == 2 }?.joinToString(" vs "),
        ).joinToString(" · ")
        T(info, 13.sp, Oct.ink2)
        Spacer(Modifier.weight(1f))
        T("按遙控器返回鍵回上一頁", 11.sp, Oct.ink3)
    }
}
