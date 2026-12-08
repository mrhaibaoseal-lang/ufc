package app.calcite3909.fightcard.tv

import android.content.Context
import android.content.Intent
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

data class UpdateInfo(
    val versionCode: Int,
    val versionName: String,
    val apkUrl: String,
    val notes: String?,
    val downloading: Boolean = false,
    val failed: Boolean = false,
)

/**
 * App 內更新：Actions 每次建置會把 APK 與 version.json 放到 tv-dist 分支。
 * 有比目前新的版本就在首頁顯示「更新」，按下去下載 APK 交給系統安裝程式（第一次會要你允許「安裝不明應用程式」）。
 */
class Updater(private val context: Context, private val repo: Repository) {

    suspend fun check(): UpdateInfo? {
        val text = repo.download(Repository.DIST + "version.json") ?: return null
        return runCatching {
            val o = JSONObject(text)
            val code = o.getInt("versionCode")
            if (code <= BuildConfig.VERSION_CODE) return null
            UpdateInfo(
                versionCode = code,
                versionName = o.optString("versionName", "?"),
                apkUrl = o.optString("apk").ifEmpty { Repository.DIST + "ufc-tv.apk" },
                notes = o.optString("notes").takeIf { it.isNotEmpty() },
            )
        }.getOrNull()
    }

    suspend fun downloadAndInstall(u: UpdateInfo): Boolean {
        val file = withContext(Dispatchers.IO) {
            runCatching {
                val dir = File(context.cacheDir, "updates").apply { mkdirs(); listFiles()?.forEach { it.delete() } }
                val out = File(dir, "ufc-tv-${u.versionCode}.apk")
                val c = URL(u.apkUrl).openConnection() as HttpURLConnection
                c.connectTimeout = 15_000
                c.readTimeout = 60_000
                try {
                    if (c.responseCode != 200) return@runCatching null
                    c.inputStream.use { input -> out.outputStream().use { input.copyTo(it) } }
                } finally {
                    c.disconnect()
                }
                out
            }.getOrNull()
        } ?: return false
        return runCatching {
            val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        }.getOrDefault(false)
    }
}
