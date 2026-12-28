package mx.abrakdabra.cuentas_claras

import android.content.ClipData
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.view.WindowManager
import androidx.annotation.RequiresApi
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

// FlutterFragmentActivity: la pide local_auth para el diálogo de la huella
// (CLAUDE.md §5r).
class MainActivity : FlutterFragmentActivity() {
    private val io = Executors.newSingleThreadExecutor()

    /** Canal del widget (§5u) y la acción con que el widget abrió la app. */
    private var widgetChannel: MethodChannel? = null
    private var launchAction: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // "Ver en la PC" (CLAUDE.md §5v): la pantalla no se apaga mientras
        // la PC lee los datos.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SCREEN_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "keepOn") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (call.arguments == true) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
                result.success(null)
            }
        // Widget de la pantalla de inicio (CLAUDE.md §5u):
        // lib/data/home_widget_gateway.dart.
        launchAction = widgetAction(intent)
        widgetChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WIDGET_CHANNEL)
            .also { channel ->
                channel.setMethodCallHandler { call, result ->
                    when (call.method) {
                        "update" -> {
                            try {
                                LibreWidget.save(this, call.arguments as? Map<*, *>)
                                LibreWidget.updateAll(this)
                                result.success(null)
                            } catch (e: Exception) {
                                result.error("widget", e.message, null)
                            }
                        }
                        "takeLaunchAction" -> {
                            result.success(launchAction)
                            launchAction = null
                        }
                        else -> result.notImplemented()
                    }
                }
            }

        // Respaldo automático (CLAUDE.md §5e): lib/data/auto_backup_gateway.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "save") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val name = call.argument<String>("name")
                val bytes = call.argument<ByteArray>("bytes")
                val keep = call.argument<Int>("keep") ?: 8
                if (name == null || bytes == null) {
                    result.error("args", "Faltan el nombre o el contenido", null)
                    return@setMethodCallHandler
                }
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                    result.error("android", "Necesita Android 10 o más nuevo", null)
                    return@setMethodCallHandler
                }
                val main = Handler(Looper.getMainLooper())
                io.execute {
                    try {
                        saveToDownloads(name, bytes, keep)
                        main.post { result.success("Descargas/$FOLDER/$name") }
                    } catch (e: Exception) {
                        main.post { result.error("save", e.message, null) }
                    }
                }
            }

        // Enviar el respaldo a otra app (CLAUDE.md §5y):
        // lib/data/share_gateway.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "share") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val name = call.argument<String>("name")
                val bytes = call.argument<ByteArray>("bytes")
                val mimeType = call.argument<String>("mimeType") ?: "*/*"
                val title = call.argument<String>("title")
                if (name == null || bytes == null) {
                    result.error("args", "Faltan el nombre o el contenido", null)
                    return@setMethodCallHandler
                }
                val main = Handler(Looper.getMainLooper())
                io.execute {
                    try {
                        val file = writeToShare(name, bytes)
                        main.post {
                            try {
                                startActivity(shareIntent(file, mimeType, title))
                                result.success(null)
                            } catch (e: Exception) {
                                result.error("share", e.message, null)
                            }
                        }
                    } catch (e: Exception) {
                        main.post { result.error("share", e.message, null) }
                    }
                }
            }

        // Actualizaciones (CLAUDE.md §5i): lib/data/update_gateway.dart. La
        // descarga la hace Dart en cacheDir/updates; aquí solo se abre el
        // instalador de Android con un FileProvider.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATES_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "updatesDir" -> {
                        val dir = File(cacheDir, UPDATES_DIR)
                        dir.mkdirs()
                        result.success(dir.absolutePath)
                    }
                    "canInstall" -> result.success(canInstallPackages())
                    "openInstallSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startActivity(
                                    Intent(
                                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                        Uri.parse("package:$packageName"),
                                    ),
                                )
                            }
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("settings", e.message, null)
                        }
                    }
                    "install" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("args", "Falta la ruta del APK", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = FileProvider.getUriForFile(
                                this,
                                "$packageName.updates",
                                File(path),
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("install", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Con la app ya abierta, el "+ Gasto" del widget llega aquí. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = widgetAction(intent) ?: return
        widgetChannel?.invokeMethod("action", action)
    }

    private fun widgetAction(intent: Intent?): String? =
        if (intent?.action == LibreWidget.ACTION_NEW_EXPENSE) "gasto" else null

    /** Android 8+ pide permiso por app para instalar APKs ("apps desconocidas"). */
    private fun canInstallPackages(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            packageManager.canRequestPackageInstalls()
        } else {
            true
        }

    /** Copia el archivo a cacheDir/share y borra los de días anteriores (el de
     *  hoy podría seguir subiendo). */
    private fun writeToShare(name: String, bytes: ByteArray): File {
        val dir = File(cacheDir, SHARE_DIR)
        dir.mkdirs()
        val yesterday = System.currentTimeMillis() - 24L * 60 * 60 * 1000
        dir.listFiles()?.forEach { if (it.lastModified() < yesterday) it.delete() }
        // Solo el nombre: nunca una ruta fuera de la carpeta.
        return File(dir, File(name).name).apply { writeBytes(bytes) }
    }

    private fun shareIntent(file: File, mimeType: String, title: String?): Intent {
        val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = mimeType
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, file.name)
            clipData = ClipData.newRawUri(file.name, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return Intent.createChooser(send, title).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
    }

    /** Escribe en Download/Cuentas Claras sin permisos y deja solo los `keep`
     *  respaldos automáticos más recientes que creó la app. */
    @RequiresApi(Build.VERSION_CODES.Q)
    private fun saveToDownloads(name: String, bytes: ByteArray, keep: Int) {
        val resolver = applicationContext.contentResolver
        val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
        val relative = "${Environment.DIRECTORY_DOWNLOADS}/$FOLDER/"
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/json")
            put(MediaStore.MediaColumns.RELATIVE_PATH, relative)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(collection, values)
            ?: throw IllegalStateException("No se pudo crear el archivo")
        try {
            val out = resolver.openOutputStream(uri)
                ?: throw IllegalStateException("No se pudo abrir el archivo")
            out.use { it.write(bytes) }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }

        // Sin permisos de lectura, la consulta solo ve los archivos de la app.
        resolver.query(
            collection,
            arrayOf(MediaStore.MediaColumns._ID),
            "${MediaStore.MediaColumns.RELATIVE_PATH} = ? AND " +
                "${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ?",
            arrayOf(relative, "$PREFIX%"),
            "${MediaStore.MediaColumns.DISPLAY_NAME} DESC",
        )?.use { cursor ->
            val idColumn = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
            var index = 0
            while (cursor.moveToNext()) {
                if (index++ >= keep) {
                    val old = ContentUris.withAppendedId(collection, cursor.getLong(idColumn))
                    resolver.delete(old, null, null)
                }
            }
        }
    }

    companion object {
        private const val CHANNEL = "cuentas_claras/backups"
        private const val FOLDER = "Cuentas Claras"
        private const val PREFIX = "cuentas-claras-auto-"
        private const val SHARE_CHANNEL = "cuentas_claras/share"
        private const val SHARE_DIR = "share"
        private const val UPDATES_CHANNEL = "cuentas_claras/updates"
        private const val UPDATES_DIR = "updates"
        private const val WIDGET_CHANNEL = "cuentas_claras/widget"
        private const val SCREEN_CHANNEL = "cuentas_claras/screen"
    }
}
