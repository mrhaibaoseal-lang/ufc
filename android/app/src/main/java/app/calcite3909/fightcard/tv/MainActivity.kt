package app.calcite3909.fightcard.tv

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.delay

/** 疊在分頁上的畫面（賽事戰卡、單場詳情），按返回鍵一層層退回 */
sealed interface Overlay {
    data class EventCard(val eventId: String, val snapshot: FightEvent) : Overlay
    data class BoutDetail(val boutId: String, val eventId: String, val snapshot: Bout, val event: FightEvent) : Overlay
}

class MainActivity : ComponentActivity() {
    private val vm: MainViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { FightCardTheme { App(vm) } }
    }

    override fun onStart() {
        super.onStart()
        vm.refresh()
        vm.startLoop()
    }

    override fun onStop() {
        vm.stopLoop()
        super.onStop()
    }
}

private val tabs = listOf("下一場", "完整戰卡", "賽事")

@Composable
fun App(vm: MainViewModel) {
    val state by vm.state.collectAsStateWithLifecycle()
    var tab by remember { mutableIntStateOf(0) }
    val stack = remember { mutableStateListOf<Overlay>() }
    val firstTab = remember { FocusRequester() }

    // 比賽時段不讓電視進螢幕保護程式
    val view = LocalView.current
    val keepOn = state.nextEvent?.isInLiveWindow() == true
    DisposableEffect(keepOn) {
        view.keepScreenOn = keepOn
        onDispose { view.keepScreenOn = false }
    }

    BackHandler(enabled = stack.isNotEmpty()) { stack.removeAt(stack.lastIndex) }

    val openBout: (Bout, FightEvent) -> Unit = { b, e -> stack.add(Overlay.BoutDetail(b.id, e.id, b, e)) }
    fun liveEvent(id: String) = state.file?.events?.firstOrNull { it.id == id }

    Box(Modifier.fillMaxSize()) {
        val top = stack.lastOrNull()
        Backdrop(
            when (top) {
                is Overlay.EventCard -> liveEvent(top.eventId) ?: top.snapshot
                is Overlay.BoutDetail -> liveEvent(top.eventId) ?: top.event
                null -> state.nextEvent
            },
        )
        when (top) {
            is Overlay.EventCard -> Box(Modifier.padding(top = 27.dp)) {
                EventCardScreen(liveEvent(top.eventId) ?: top.snapshot, openBout, focusFirst = true)
            }
            is Overlay.BoutDetail -> {
                val ev = liveEvent(top.eventId) ?: top.event
                BoutDetailScreen(ev.bouts.firstOrNull { it.id == top.boutId } ?: top.snapshot, ev)
            }
            null -> Column(Modifier.fillMaxSize()) {
                TopBar(tab, { tab = it }, firstTab, state)
                Box(Modifier.weight(1f)) {
                    when (tab) {
                        0 -> HomeScreen(state, openBout, vm::installUpdate, vm::refresh)
                        1 -> EventCardScreen(state.nextEvent, openBout)
                        else -> EventsScreen(state) { stack.add(Overlay.EventCard(it.id, it)) }
                    }
                }
            }
        }
    }

    LaunchedEffect(Unit) {
        delay(300)
        runCatching { firstTab.requestFocus() }
    }
}

@Composable
private fun TopBar(selected: Int, onSelect: (Int) -> Unit, firstTab: FocusRequester, state: UiState) {
    Row(
        Modifier.fillMaxWidth().padding(start = 48.dp, end = 48.dp, top = 22.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        T("UFC", 18.sp, Oct.red, FontWeight.Black)
        T("FightCard", 18.sp, weight = FontWeight.Black)
        Spacer(Modifier.width(18.dp))
        tabs.forEachIndexed { i, name ->
            val m = Modifier
                .then(if (i == 0) Modifier.focusRequester(firstTab) else Modifier)
                .onFocusChanged { if (it.isFocused && selected != i) onSelect(i) }
            FocusCard(
                onClick = { onSelect(i) },
                modifier = m,
                shape = RoundedCornerShape(50),
                container = if (selected == i) Oct.red else Oct.card.copy(alpha = 0.6f),
            ) {
                T(name, 14.sp, weight = if (selected == i) FontWeight.Bold else FontWeight.Medium,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp))
            }
        }
        Spacer(Modifier.weight(1f))
        val status = when {
            state.loading -> "更新中…"
            state.offline -> "離線"
            state.liveUpdatedAt != null && state.nextEvent?.isInLiveWindow() == true -> "即時 ${TW.short(state.liveUpdatedAt)}"
            else -> "v${BuildConfig.VERSION_NAME}"
        }
        T(status, 12.sp, Oct.ink3)
    }
}
