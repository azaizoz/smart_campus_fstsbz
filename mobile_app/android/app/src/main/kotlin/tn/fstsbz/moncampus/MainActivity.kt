package tn.fstsbz.moncampus

import android.Manifest
import android.content.ContentUris
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.util.Size
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/**
 * Pomodoro « Musique »: reads the phone music library (MediaStore)
 * so every song on the phone shows up in the app automatically.
 * Channel: tn.fstsbz.moncampus/music_library
 *  - hasPermission() -> Boolean
 *  - requestPermission() -> Boolean (system dialog)
 *  - querySongs() -> List<Map> (id, uri, title, artist, album,
 *    durationMs, dateAdded seconds)
 *  - artwork(id) -> JPEG bytes or null
 */
class MainActivity : AudioServiceActivity() {
    private var pendingPermissionResult: MethodChannel.Result? = null

    private val audioPermission: String
        get() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }

    private fun hasAudioPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, audioPermission) ==
            PackageManager.PERMISSION_GRANTED

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "tn.fstsbz.moncampus/music_library"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(hasAudioPermission())
                "requestPermission" -> {
                    if (hasAudioPermission()) {
                        result.success(true)
                    } else {
                        pendingPermissionResult?.success(false)
                        pendingPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this, arrayOf(audioPermission), REQUEST_AUDIO
                        )
                    }
                }
                "querySongs" -> {
                    if (!hasAudioPermission()) {
                        result.success(emptyList<Map<String, Any?>>())
                    } else {
                        Thread {
                            val songs = try {
                                querySongs()
                            } catch (e: Exception) {
                                emptyList()
                            }
                            runOnUiThread { result.success(songs) }
                        }.start()
                    }
                }
                "artwork" -> {
                    val id = (call.argument<Number>("id"))?.toLong()
                    if (id == null || !hasAudioPermission()) {
                        result.success(null)
                    } else {
                        Thread {
                            val bytes = try {
                                artwork(id)
                            } catch (e: Exception) {
                                null
                            }
                            runOnUiThread { result.success(bytes) }
                        }.start()
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_AUDIO) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
        }
    }

    private fun querySongs(): List<Map<String, Any?>> {
        val collection = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        } else {
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        }
        // Folder column: RELATIVE_PATH on Android 10+, DATA before.
        val pathColumn = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Audio.Media.RELATIVE_PATH
        } else {
            MediaStore.Audio.Media.DATA
        }
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.DATE_ADDED,
            pathColumn
        )
        // Real songs only: flagged as music, or long enough to be a
        // track; never ringtones/alarms/notifications, and never
        // app/system audios under an Android/ folder (WhatsApp voice
        // notes, app sounds) — the student asked for real music only.
        val selection =
            "(${MediaStore.Audio.Media.IS_MUSIC} != 0 OR " +
                "${MediaStore.Audio.Media.DURATION} >= 60000) AND " +
                "(${MediaStore.Audio.Media.IS_RINGTONE} = 0 OR " +
                "${MediaStore.Audio.Media.IS_RINGTONE} IS NULL) AND " +
                "(${MediaStore.Audio.Media.IS_ALARM} = 0 OR " +
                "${MediaStore.Audio.Media.IS_ALARM} IS NULL) AND " +
                "(${MediaStore.Audio.Media.IS_NOTIFICATION} = 0 OR " +
                "${MediaStore.Audio.Media.IS_NOTIFICATION} IS NULL) AND " +
                "($pathColumn IS NULL OR (" +
                "$pathColumn NOT LIKE 'Android/%' AND " +
                "$pathColumn NOT LIKE '%/Android/%'))"
        val songs = mutableListOf<Map<String, Any?>>()
        contentResolver.query(
            collection, projection, selection, null,
            "${MediaStore.Audio.Media.DATE_ADDED} DESC"
        )?.use { cursor ->
            val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val titleCol =
                cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val artistCol =
                cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val albumCol =
                cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
            val durationCol =
                cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val dateCol =
                cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_ADDED)
            val pathCol = cursor.getColumnIndexOrThrow(pathColumn)
            while (cursor.moveToNext()) {
                val relativePath = cursor.getString(pathCol) ?: ""
                // Belt and braces with the SQL filter above.
                val segments = relativePath.lowercase().split('/')
                if ("android" in segments) continue
                val id = cursor.getLong(idCol)
                val uri = ContentUris.withAppendedId(collection, id)
                songs.add(
                    mapOf(
                        "id" to id,
                        "uri" to uri.toString(),
                        "title" to cursor.getString(titleCol),
                        "artist" to cursor.getString(artistCol),
                        "album" to cursor.getString(albumCol),
                        "durationMs" to cursor.getLong(durationCol),
                        "dateAdded" to cursor.getLong(dateCol),
                        "relativePath" to relativePath
                    )
                )
            }
        }
        return songs
    }

    private fun artwork(id: Long): ByteArray? {
        val collection = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        } else {
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        }
        val uri: Uri = ContentUris.withAppendedId(collection, id)
        val bitmap: Bitmap? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                contentResolver.loadThumbnail(uri, Size(192, 192), null)
            } catch (e: Exception) {
                null
            }
        } else {
            try {
                contentResolver.openInputStream(uri)?.use {
                    BitmapFactory.decodeStream(it)
                }
            } catch (e: Exception) {
                null
            }
        }
        if (bitmap == null) return null
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.JPEG, 80, out)
        return out.toByteArray()
    }

    companion object {
        private const val REQUEST_AUDIO = 7102
    }
}
