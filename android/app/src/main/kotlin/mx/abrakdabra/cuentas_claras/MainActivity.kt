package mx.abrakdabra.cuentas_claras

import android.content.ContentUris
import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.annotation.RequiresApi
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val io = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
    }
}
