package app.calcite3909.fightcard.tv

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/** 下載與離線快取：跟 iOS 版讀同一份 data 分支的 JSON，最後一份成功的存在 App 私有空間。 */
class Repository(context: Context) {
    private val dir = File(context.filesDir, "data").apply { mkdirs() }

    companion object {
        const val DATA = "https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/data/"
        const val EVENTS = DATA + "events.json"
        const val TWITCH = DATA + "twitch.json"
        const val ESPN = "https://site.api.espn.com/apis/site/v2/sports/mma/ufc/scoreboard"
        const val DIST = "https://raw.githubusercontent.com/mrhaibaoseal-lang/ufc/tv-dist/"
    }

    suspend fun download(url: String): String? = withContext(Dispatchers.IO) {
        runCatching {
            val c = URL(url).openConnection() as HttpURLConnection
            c.connectTimeout = 15_000
            c.readTimeout = 20_000
            c.useCaches = false
            c.setRequestProperty("Cache-Control", "no-cache")
            try {
                if (c.responseCode != 200) null else c.inputStream.bufferedReader().use { it.readText() }
            } finally {
                c.disconnect()
            }
        }.getOrNull()
    }

    fun read(name: String): String? = runCatching { File(dir, name).takeIf { it.exists() }?.readText() }.getOrNull()

    fun write(name: String, text: String) {
        runCatching {
            val f = File(dir, name)
            f.parentFile?.mkdirs()
            val tmp = File(f.parentFile, f.name + ".tmp")
            tmp.writeText(text)
            tmp.renameTo(f)
        }
    }
}
