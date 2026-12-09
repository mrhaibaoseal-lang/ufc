package app.calcite3909.fightcard.tv

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.time.Instant

data class UiState(
    val file: EventsFile? = null,
    val twitch: TwitchStatus? = null,
    val yearEvents: List<FightEvent> = emptyList(),
    val loading: Boolean = false,
    val offline: Boolean = false,
    val liveUpdatedAt: Instant? = null,
    val update: UpdateInfo? = null,
) {
    val nextEvent: FightEvent? get() = file?.nextEvent

    /** 即將到來（今年＋明年），下一場用 events.json 的版本（有即時戰況與賠率） */
    val upcoming: List<FightEvent>
        get() {
            val fresh = file?.events.orEmpty()
            val ids = fresh.map { it.id }.toSet()
            return (fresh.filter { it.status != "post" } + yearEvents.filter { it.status != "post" && it.id !in ids })
                .filter { it.bouts.isNotEmpty() }
                .sortedBy { it.startAt ?: Instant.MAX }
        }

    /** 最近打完的賽事（新到舊） */
    val recent: List<FightEvent>
        get() = yearEvents.filter { it.status == "post" && it.bouts.isNotEmpty() }
            .sortedByDescending { it.startAt ?: Instant.MIN }
            .take(30)
}

class MainViewModel(app: Application) : AndroidViewModel(app) {
    private val repo = Repository(app)
    private val updater = Updater(app, repo)
    private val _state = MutableStateFlow(UiState())
    val state: StateFlow<UiState> = _state.asStateFlow()
    private var loop: Job? = null
    private var refreshing = false

    init {
        val file = repo.read("events.json")?.let { runCatching { Parse.events(it) }.getOrNull() }
        val tw = repo.read("twitch.json")?.let { runCatching { Parse.twitch(it) }.getOrNull() }
        _state.value = UiState(file = file, twitch = tw, yearEvents = cachedYears())
    }

    private fun years(): List<Int> { val y = TW.year(); return listOf(y - 1, y, y + 1) }

    private fun cachedYears(): List<FightEvent> = years().flatMap { y ->
        repo.read("years/$y.json")?.let { runCatching { Parse.events(it).events }.getOrNull() }.orEmpty()
    }

    fun refresh() {
        viewModelScope.launch { refreshNow() }
    }

    private suspend fun refreshNow() {
        if (refreshing) return
        refreshing = true
        _state.update { it.copy(loading = true) }
        try {
            val text = repo.download(Repository.EVENTS)
            val f = text?.let { runCatching { Parse.events(it) }.getOrNull() }
            if (f == null || f.events.none { it.bouts.isNotEmpty() }) {
                _state.update { it.copy(offline = true) }
                return
            }
            repo.write("events.json", text!!)
            _state.update { it.copy(file = f, offline = false) }
            refreshTwitch()
            refreshLive()
            refreshYears()
            _state.update { it.copy(update = updater.check()) }
        } finally {
            refreshing = false
            _state.update { it.copy(loading = false) }
        }
    }

    private suspend fun refreshTwitch() {
        val t = repo.download(Repository.TWITCH) ?: return
        val tw = runCatching { Parse.twitch(t) }.getOrNull() ?: return
        repo.write("twitch.json", t)
        _state.update { it.copy(twitch = tw) }
    }

    private suspend fun refreshYears() {
        for (y in years()) {
            val t = repo.download(Repository.DATA + "years/$y.json") ?: continue
            val f = runCatching { Parse.events(t) }.getOrNull() ?: continue
            if (f.events.isNotEmpty()) repo.write("years/$y.json", t)
        }
        _state.update { it.copy(yearEvents = cachedYears()) }
    }

    /** 直接讀 ESPN，把各場狀態、回合、結果蓋到目前的資料上（同 iOS EventStore.refreshLive） */
    private suspend fun refreshLive() {
        val text = repo.download(Repository.ESPN) ?: return
        val updates = runCatching { Parse.scoreboard(text) }.getOrNull() ?: return
        val f = _state.value.file ?: return
        var changed = false
        val events = f.events.map { ev ->
            val entry = updates[ev.id] ?: return@map ev
            changed = true
            val (evStatus, bouts) = entry
            ev.copy(
                status = if (ev.status == "post" && evStatus == "pre") ev.status else evStatus,
                bouts = ev.bouts.map { b ->
                    val u = bouts[b.id] ?: return@map b
                    if (b.status == "post" && u.status != "post") b
                    else b.copy(status = u.status, statusText = u.statusText, round = u.round, clock = u.clock,
                        winner = u.winner, result = u.result)
                },
            )
        }
        if (changed) _state.update { it.copy(file = EventsFile(events), liveUpdatedAt = Instant.now()) }
    }

    /** 前景時：有場次在打每 15 秒、比賽時段每 30 秒、其他時間每 10 分鐘 */
    fun startLoop() {
        loop?.cancel()
        loop = viewModelScope.launch {
            var tick = 0
            while (isActive) {
                val ev = _state.value.nextEvent
                val inWindow = ev?.isInLiveWindow() ?: false
                val fighting = ev?.liveBout != null
                delay(if (fighting) 15_000L else if (inWindow) 30_000L else 600_000L)
                if (inWindow) {
                    tick++
                    refreshLive()
                    if (tick % (if (fighting) 4 else 2) == 0) refreshTwitch()
                } else {
                    tick = 0
                    refreshNow()
                }
            }
        }
    }

    fun stopLoop() {
        loop?.cancel()
        loop = null
    }

    fun installUpdate() {
        val u = _state.value.update ?: return
        viewModelScope.launch {
            _state.update { it.copy(update = u.copy(downloading = true)) }
            val ok = updater.downloadAndInstall(u)
            _state.update { it.copy(update = u.copy(downloading = false, failed = !ok)) }
        }
    }
}
