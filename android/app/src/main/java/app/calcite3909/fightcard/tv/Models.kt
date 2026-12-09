package app.calcite3909.fightcard.tv

import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

// 跟 iOS 版同一份 events.json（schemaVersion 1），欄位說明見 HANDOFF.md。
// 解析採寬鬆模式：少欄位補預設值，單一賽事／場次壞掉只略過那一筆。

data class Fighter(
    val id: String,
    val name: String,
    val record: String?,
    val country: String?,
    val headshotUrl: String?,
) {
    val initials: String
        get() = name.split(" ").filter { it.isNotBlank() }.take(2).joinToString("") { it.take(1) }.uppercase()
}

data class BoutResult(
    val method: String?,
    val round: Int?,
    val time: String?,
    val scores: List<String>?,
) {
    val methodText: String?
        get() = when (method) {
            "KO/TKO" -> "KO/TKO"
            "Submission" -> "降服"
            "Decision" -> "判定"
            "DQ" -> "取消資格"
            "Draw" -> "平手"
            "No Contest" -> "無效比賽"
            else -> method
        }

    /** 例：「KO/TKO · 第 2 回合 4:58」「判定 · 30-27, 29-28, 29-28」 */
    val summary: String
        get() {
            val parts = mutableListOf<String>()
            methodText?.let { parts += it }
            if (method == "Decision" && !scores.isNullOrEmpty()) {
                parts += scores.joinToString(", ") { sc ->
                    val n = sc.split("-").mapNotNull { it.trim().toIntOrNull() }
                    if (n.size == 2 && n[0] < n[1]) "${n[1]}-${n[0]}" else sc
                }
            } else if (round != null) {
                parts += "第 $round 回合" + (time?.let { " $it" } ?: "")
            }
            return parts.joinToString(" · ")
        }
}

data class Odds(val red: Int, val blue: Int) {
    /** 去掉莊家抽水後的隱含勝率（紅角） */
    val redProbability: Double
        get() {
            val r = implied(red); val b = implied(blue)
            return if (r + b > 0) r / (r + b) else 0.5
        }

    companion object {
        fun implied(a: Int): Double = when {
            a <= -100 -> -a.toDouble() / (-a + 100)
            a >= 100 -> 100.0 / (a + 100)
            else -> 0.5
        }
        fun american(v: Int) = if (v > 0) "+$v" else "$v"
    }
}

data class Bout(
    val id: String,
    val order: Int,
    val segment: String,
    val weightClass: String?,
    val rounds: Int?,
    val titleFight: Boolean,
    val scheduledAt: Instant?,
    val status: String,
    val statusText: String?,
    val red: Fighter,
    val blue: Fighter,
    val winner: String?,
    val round: Int?,
    val clock: String?,
    val result: BoutResult?,
    val odds: Odds?,
) {
    val isLive get() = status == "in"
    val isDone get() = status == "post"
    val winnerFighter: Fighter? get() = when (winner) { "red" -> red; "blue" -> blue; else -> null }

    /** 「LIVE · 第 2 回合 3:12」「Oliveira 勝 · KO/TKO · 第 1 回合 2:01」「12/13（日）11:00」 */
    val stateText: String
        get() = when {
            isLive -> buildString {
                append("LIVE")
                round?.let { append(" · 第 $it 回合") }
                clock?.takeIf { it.isNotBlank() }?.let { append(" $it") }
            }
            isDone -> listOfNotNull(winnerFighter?.let { "${it.name} 勝" }, result?.summary?.takeIf { it.isNotBlank() })
                .joinToString(" · ").ifEmpty { "已結束" }
            else -> scheduledAt?.let { TW.time(it) } ?: "時間未定"
        }

    val subtitle: String
        get() = listOfNotNull(
            WeightClass.zh(weightClass),
            if (titleFight) "冠軍戰" else null,
            rounds?.let { "$it 回合" },
        ).joinToString(" · ")
}

data class Venue(val name: String?, val city: String?, val country: String?) {
    val text: String get() = listOfNotNull(name, city, country).filter { it.isNotBlank() }.joinToString(" · ")
}

data class FightEvent(
    val id: String,
    val name: String?,
    val shortName: String?,
    val startAt: Instant?,
    val mainCardAt: Instant?,
    val status: String,
    val venue: Venue?,
    val bouts: List<Bout>,
    val posterUrl: String?,
    val thumbUrl: String?,
) {
    val title: String get() = name ?: shortName ?: "UFC"
    val liveBout: Bout? get() = bouts.lastOrNull { it.status == "in" }
    val mainEvent: Bout? get() = bouts.firstOrNull()
    val displayDate: String get() = (mainCardAt ?: startAt)?.let { TW.time(it) } ?: "日期未定"

    /** 開打前 15 分到主卡後 6 小時之間，或已經有場次在打 */
    fun isInLiveWindow(now: Instant = Instant.now()): Boolean {
        if (status == "in" || bouts.any { it.status == "in" }) return true
        if (status == "post" || startAt == null || mainCardAt == null) return false
        return now >= startAt.minusSeconds(900) && now <= mainCardAt.plusSeconds(6 * 3600)
    }

    /** 主卡、副卡、早場 */
    val segments: List<Pair<String, List<Bout>>>
        get() = listOf("main", "prelims", "early_prelims").mapNotNull { key ->
            bouts.filter { it.segment == key }.takeIf { it.isNotEmpty() }?.let { key to it }
        }
}

data class EventsFile(val events: List<FightEvent>) {
    /** 下一場（或正在打的）賽事；全部打完時退回最近打完的那場 */
    val nextEvent: FightEvent?
        get() {
            val now = Instant.now()
            return events
                .filter { it.bouts.isNotEmpty() && it.status != "post" && (it.mainCardAt ?: now) > now.minusSeconds(8 * 3600) }
                .minByOrNull { it.startAt ?: Instant.MAX }
                ?: events.filter { it.bouts.isNotEmpty() }.maxByOrNull { it.startAt ?: Instant.MIN }
        }
}

data class TwitchStatus(val generatedAt: Instant?, val live: Boolean, val streamTitle: String?) {
    /** 排程最多 30 分鐘跑一次；超過 45 分鐘的「直播中」就不信了 */
    val isLiveNow: Boolean
        get() = live && generatedAt != null && Instant.now().epochSecond - generatedAt.epochSecond < 45 * 60
}

object SegmentName {
    fun text(key: String) = when (key) { "main" -> "主卡"; "prelims" -> "副卡"; else -> "早場" }
}

object WeightClass {
    private val map = mapOf(
        "strawweight" to "草量級", "flyweight" to "蠅量級", "bantamweight" to "雛量級",
        "featherweight" to "羽量級", "lightweight" to "輕量級", "welterweight" to "次中量級",
        "middleweight" to "中量級", "light heavyweight" to "輕重量級", "heavyweight" to "重量級",
        "catchweight" to "協議體重", "catch weight" to "協議體重", "open weight" to "無差別級",
    )

    fun zh(s: String?): String? {
        if (s.isNullOrBlank()) return s
        var name: String = s
        var women = false
        for (p in listOf("W ", "Women's ", "Womens ")) if (name.startsWith(p)) { name = name.removePrefix(p); women = true }
        val zh = map[name.trim().lowercase()] ?: return s
        return (if (women) "女子" else "") + zh
    }
}

/** 台灣時間 */
object TW {
    val zone: ZoneId = ZoneId.of("Asia/Taipei")
    private val locale = Locale.TRADITIONAL_CHINESE
    private val full = DateTimeFormatter.ofPattern("M/d（EEE）HH:mm", locale).withZone(zone)
    private val hm = DateTimeFormatter.ofPattern("HH:mm", locale).withZone(zone)
    private val date = DateTimeFormatter.ofPattern("yyyy/M/d", locale).withZone(zone)

    fun time(i: Instant): String = full.format(i)
    fun short(i: Instant): String = hm.format(i)
    fun date(i: Instant): String = date.format(i)
    fun year(i: Instant = Instant.now()): Int = i.atZone(zone).year
}

// MARK: 解析

object Parse {
    /** ESPN 有時給 "2026-12-13T02:00Z"（沒有秒） */
    fun date(s: String?): Instant? {
        if (s.isNullOrBlank()) return null
        return try { Instant.parse(s) } catch (_: Exception) {
            try { OffsetDateTime.parse(s).toInstant() } catch (_: Exception) {
                if (s.endsWith("Z") && s.length == 17) runCatching { Instant.parse(s.dropLast(1) + ":00Z") }.getOrNull() else null
            }
        }
    }

    private fun JSONObject.str(k: String): String? = if (isNull(k)) null else optString(k).takeIf { it.isNotEmpty() }
    private fun JSONObject.int(k: String): Int? = if (has(k) && !isNull(k)) (opt(k) as? Number)?.toInt() ?: optString(k).toIntOrNull() else null

    private inline fun <T> JSONArray?.lossy(f: (JSONObject) -> T?): List<T> {
        if (this == null) return emptyList()
        val out = ArrayList<T>(length())
        for (i in 0 until length()) {
            val o = optJSONObject(i) ?: continue
            runCatching { f(o) }.getOrNull()?.let { out += it }
        }
        return out
    }

    fun events(text: String): EventsFile {
        val root = JSONObject(text)
        return EventsFile(root.optJSONArray("events").lossy { event(it) })
    }

    private fun event(o: JSONObject): FightEvent {
        val v = o.optJSONObject("venue")
        return FightEvent(
            id = o.getString("id"),
            name = o.str("name"),
            shortName = o.str("shortName"),
            startAt = date(o.str("startAt")),
            mainCardAt = date(o.str("mainCardAt")),
            status = o.str("status") ?: "pre",
            venue = v?.let { Venue(it.str("name"), it.str("city"), it.str("country")) },
            bouts = o.optJSONArray("bouts").lossy { bout(it) }.sortedBy { it.order },
            posterUrl = o.str("posterUrl"),
            thumbUrl = o.str("thumbUrl"),
        )
    }

    private fun fighter(o: JSONObject) = Fighter(
        id = o.getString("id"),
        name = o.str("name") ?: "TBA",
        record = o.str("record"),
        country = o.str("country"),
        headshotUrl = o.str("headshotUrl"),
    )

    private fun bout(o: JSONObject): Bout {
        val r = o.optJSONObject("result")
        val od = o.optJSONObject("odds")
        return Bout(
            id = o.getString("id"),
            order = o.int("order") ?: 99,
            segment = o.str("segment") ?: "main",
            weightClass = o.str("weightClass"),
            rounds = o.int("rounds"),
            titleFight = o.optBoolean("titleFight", false),
            scheduledAt = date(o.str("scheduledAt")),
            status = o.str("status") ?: "pre",
            statusText = o.str("statusText"),
            red = fighter(o.getJSONObject("red")),
            blue = fighter(o.getJSONObject("blue")),
            winner = o.str("winner"),
            round = o.int("round"),
            clock = o.str("clock"),
            result = r?.let { result(it) },
            odds = od?.let { j -> val a = j.int("red"); val b = j.int("blue"); if (a != null && b != null) Odds(a, b) else null },
        )
    }

    private fun result(o: JSONObject): BoutResult {
        val sc = o.optJSONArray("scores")
        return BoutResult(
            method = o.str("method"),
            round = o.int("round"),
            time = o.str("time"),
            scores = sc?.let { a -> (0 until a.length()).mapNotNull { a.optString(it).takeIf { s -> s.isNotEmpty() } } },
        )
    }

    fun twitch(text: String): TwitchStatus {
        val o = JSONObject(text)
        return TwitchStatus(
            generatedAt = date(o.str("generatedAt")),
            live = o.optBoolean("live", false),
            streamTitle = o.optJSONObject("stream")?.str("title"),
        )
    }

    /** ESPN scoreboard → [eventId: (eventStatus, [boutId: 更新])] */
    data class LiveUpdate(
        val status: String, val statusText: String?, val round: Int?, val clock: String?,
        val winner: String?, val result: BoutResult?,
    )

    private val methods = listOf(
        "decision" to "Decision", "kotko" to "KO/TKO", "tko" to "KO/TKO", "ko" to "KO/TKO",
        "submission" to "Submission", "disqualif" to "DQ", "dq" to "DQ", "draw" to "Draw", "no contest" to "No Contest",
    )

    fun scoreboard(text: String): Map<String, Pair<String, Map<String, LiveUpdate>>> {
        val out = HashMap<String, Pair<String, Map<String, LiveUpdate>>>()
        val events = JSONObject(text).optJSONArray("events") ?: return out
        for (i in 0 until events.length()) {
            val ev = events.optJSONObject(i) ?: continue
            val id = ev.str("id") ?: continue
            val evState = ev.optJSONObject("status")?.optJSONObject("type")?.str("state") ?: "pre"
            val bouts = HashMap<String, LiveUpdate>()
            ev.optJSONArray("competitions").lossy { c -> c }.forEach { c ->
                val cid = c.str("id") ?: return@forEach
                runCatching { bouts[cid] = liveUpdate(c) }
            }
            out[id] = evState to bouts
        }
        return out
    }

    private fun liveUpdate(c: JSONObject): LiveUpdate {
        val comps = c.optJSONArray("competitors").lossy { it }.sortedBy { it.int("order") ?: 9 }
        val st = c.optJSONObject("status")
        val type = st?.optJSONObject("type")
        val state = type?.str("state") ?: "pre"
        val winner = when {
            comps.getOrNull(0)?.optBoolean("winner") == true -> "red"
            comps.getOrNull(1)?.optBoolean("winner") == true -> "blue"
            else -> null
        }
        val period = st?.int("period")
        val clock = st?.str("displayClock")
        var result: BoutResult? = null
        if (state == "post") {
            var method: String? = null
            for (d in c.optJSONArray("details").lossy { it }) {
                val t = (d.optJSONObject("type")?.str("text") ?: "").lowercase()
                if (!(t.startsWith("unofficial winner") || t.startsWith("official winner") || t.contains("draw"))) continue
                method = methods.firstOrNull { t.contains(it.first) }?.second
                if (method != null) break
            }
            var scores: List<String>? = null
            if (comps.size == 2) {
                val a = comps[0].optJSONArray("linescores")?.optJSONObject(0)?.optJSONArray("linescores")
                val b = comps[1].optJSONArray("linescores")?.optJSONObject(0)?.optJSONArray("linescores")
                if (a != null && b != null && a.length() > 0) {
                    scores = (0 until minOf(a.length(), b.length())).map { k ->
                        "${a.optJSONObject(k)?.optDouble("value", 0.0)?.toInt() ?: 0}-${b.optJSONObject(k)?.optDouble("value", 0.0)?.toInt() ?: 0}"
                    }
                }
            }
            result = BoutResult(method, period, clock, scores)
        }
        return LiveUpdate(state, type?.str("shortDetail"), period, clock, winner, result)
    }
}
