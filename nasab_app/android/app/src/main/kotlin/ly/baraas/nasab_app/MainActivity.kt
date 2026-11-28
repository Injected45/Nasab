package ly.baraas.nasab_app

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // In-app update of the direct APK (see lib/update).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nasab/update")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "updatesDir" -> {
                            val dir = File(cacheDir, "updates")
                            dir.mkdirs()
                            result.success(dir.absolutePath)
                        }
                        "abis" -> result.success(Build.SUPPORTED_ABIS.toList())
                        "canInstall" -> result.success(
                            Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                                packageManager.canRequestPackageInstalls(),
                        )
                        "openInstallSettings" -> {
                            startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName"),
                                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                            )
                            result.success(true)
                        }
                        "install" -> {
                            val path = call.arguments as? String
                            val file = if (path == null) null else File(path)
                            val dir = File(cacheDir, "updates")
                            // only a file this app itself downloaded into its own folder
                            if (file == null || !file.isFile ||
                                file.canonicalFile.parentFile != dir.canonicalFile
                            ) {
                                result.error("bad_file", "not an update file", null)
                            } else {
                                val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
                                startActivity(
                                    Intent(Intent.ACTION_VIEW)
                                        .setDataAndType(uri, "application/vnd.android.package-archive")
                                        .addFlags(
                                            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                                Intent.FLAG_ACTIVITY_NEW_TASK or
                                                Intent.FLAG_ACTIVITY_CLEAR_TASK,
                                        ),
                                )
                                result.success(true)
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("update_failed", e.message, null)
                }
            }
    }
}
