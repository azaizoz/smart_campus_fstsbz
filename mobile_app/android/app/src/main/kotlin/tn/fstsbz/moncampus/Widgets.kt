package tn.fstsbz.moncampus

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.BitmapFactory
import android.net.Uri
import android.view.KeyEvent
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import org.json.JSONArray

/**
 * Android home-screen widgets (preview approved 2026-12-19).
 * Native RemoteViews reading the local snapshot written by Flutter
 * (home_widgets.dart). No network, no Flutter engine, no grades.
 */

private fun launch(context: Context, uri: String): PendingIntent =
    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse(uri))


/** Epoch values saved from Dart may be Int (0) or Long; getLong
 * crashes on the Int form, so read through Number. */
private fun SharedPreferences.safeLong(key: String): Long =
    (all[key] as? Number)?.toLong() ?: 0L

private fun loggedIn(data: SharedPreferences): Boolean =
    data.getBoolean("logged_in", false)

private fun staleTag(data: SharedPreferences): String? {
  val updated = data.safeLong("updated_at")
  if (updated <= 0L) return null
  if (System.currentTimeMillis() - updated < 60 * 60 * 1000L) return null
  val time = SimpleDateFormat("HH:mm", Locale.FRANCE).format(Date(updated))
  return "maj $time"
}

private fun applyStale(views: RemoteViews, id: Int, data: SharedPreferences) {
  val tag = staleTag(data)
  if (tag == null) {
    views.setViewVisibility(id, View.GONE)
  } else {
    views.setTextViewText(id, tag)
    views.setViewVisibility(id, View.VISIBLE)
  }
}

private fun loginState(views: RemoteViews, context: Context, rootId: Int, titleId: Int, metaId: Int) {
  views.setTextViewText(titleId, "Mon Campus")
  views.setTextViewText(metaId, "Connecte-toi pour voir ton emploi")
  views.setOnClickPendingIntent(rootId, launch(context, "moncampus://login"))
}

class NextCourseWidgetProvider : HomeWidgetProvider() {
  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    appWidgetIds.forEach { widgetId ->
      val views = RemoteViews(context.packageName, R.layout.widget_next_course)
      if (!loggedIn(widgetData)) {
        loginState(views, context, R.id.next_root, R.id.next_title, R.id.next_meta)
        views.setViewVisibility(R.id.next_tag, View.GONE)
        views.setViewVisibility(R.id.next_after, View.GONE)
        views.setViewVisibility(R.id.next_dot, View.GONE)
      } else {
        val title = widgetData.getString("next_title", "") ?: ""
        val start = widgetData.safeLong("next_start_epoch")
        val end = widgetData.safeLong("next_end_epoch")
        val cancelled = widgetData.getBoolean("next_cancelled", false)
        val day = widgetData.getInt("next_day", 0)
        views.setOnClickPendingIntent(
            R.id.next_root, launch(context, "moncampus://emploi?day=$day"))
        if (title.isEmpty() || start <= 0L) {
          views.setTextViewText(R.id.next_title, "Aucun cours à venir")
          views.setTextViewText(R.id.next_meta, "Profite de ta journée")
          views.setViewVisibility(R.id.next_tag, View.GONE)
          views.setViewVisibility(R.id.next_after, View.GONE)
          views.setViewVisibility(R.id.next_dot, View.GONE)
        } else {
          views.setTextViewText(R.id.next_title, title)
          views.setTextViewText(R.id.next_meta, widgetData.getString("next_meta", "") ?: "")
          val now = System.currentTimeMillis()
          val tag: String
          val tagBg: Int
          when {
            cancelled -> {
              tag = "ANNULÉ"
              tagBg = R.drawable.widget_chip_pink
            }
            now in start until end -> {
              tag = "en cours"
              tagBg = R.drawable.widget_chip_lime
            }
            start - now < 60 * 60 * 1000L -> {
              val minutes = ((start - now) / 60000L).coerceAtLeast(1L)
              tag = "dans $minutes min"
              tagBg = R.drawable.widget_chip_lime
            }
            daysBetween(now, start) == 0 -> {
              tag = "aujourd'hui " +
                  SimpleDateFormat("HH:mm", Locale.FRANCE).format(Date(start))
              tagBg = R.drawable.widget_chip_lime
            }
            isTomorrow(start) -> {
              tag = "demain " + SimpleDateFormat("HH:mm", Locale.FRANCE).format(Date(start))
              tagBg = R.drawable.widget_chip_lime
            }
            else -> {
              val days = daysBetween(now, start)
              tag = "dans $days j"
              tagBg = R.drawable.widget_chip_lime
            }
          }
          views.setTextViewText(R.id.next_tag, tag)
          views.setInt(R.id.next_tag, "setBackgroundResource", tagBg)
          views.setViewVisibility(R.id.next_tag, View.VISIBLE)
          val after = widgetData.getString("next_after", "") ?: ""
          if (cancelled && after.isNotEmpty()) {
            views.setTextViewText(R.id.next_after, after)
            views.setViewVisibility(R.id.next_after, View.VISIBLE)
          } else {
            views.setViewVisibility(R.id.next_after, View.GONE)
          }
          when (widgetData.getString("next_presence", "")) {
            "present" -> {
              views.setImageViewResource(R.id.next_dot, R.drawable.widget_dot_green)
              views.setViewVisibility(R.id.next_dot, View.VISIBLE)
            }
            "absent" -> {
              views.setImageViewResource(R.id.next_dot, R.drawable.widget_dot_pink)
              views.setViewVisibility(R.id.next_dot, View.VISIBLE)
            }
            else -> views.setViewVisibility(R.id.next_dot, View.GONE)
          }
        }
      }
      applyStale(views, R.id.next_stale, widgetData)
      appWidgetManager.updateAppWidget(widgetId, views)
    }
  }
}

class EmploiWidgetProvider : HomeWidgetProvider() {
  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    val rowIds = listOf(
        Triple(R.id.row1, R.id.row1_time, R.id.row1_title),
        Triple(R.id.row2, R.id.row2_time, R.id.row2_title),
        Triple(R.id.row3, R.id.row3_time, R.id.row3_title),
        Triple(R.id.row4, R.id.row4_time, R.id.row4_title),
        Triple(R.id.row5, R.id.row5_time, R.id.row5_title),
    )
    val dotIds = listOf(R.id.row1_dot, R.id.row2_dot, R.id.row3_dot, R.id.row4_dot, R.id.row5_dot)
    appWidgetIds.forEach { widgetId ->
      val views = RemoteViews(context.packageName, R.layout.widget_emploi)
      views.setTextViewText(
          R.id.emploi_header, widgetData.getString("today_label", "Emploi du jour") ?: "Emploi du jour")
      views.setOnClickPendingIntent(R.id.emploi_header, launch(context, "moncampus://emploi"))
      if (!loggedIn(widgetData)) {
        views.setTextViewText(R.id.emploi_empty, "Connecte-toi pour voir ton emploi")
        views.setViewVisibility(R.id.emploi_empty, View.VISIBLE)
        views.setOnClickPendingIntent(R.id.emploi_root, launch(context, "moncampus://login"))
        rowIds.forEach { views.setViewVisibility(it.first, View.GONE) }
        views.setViewVisibility(R.id.emploi_extra, View.GONE)
      } else {
        val rows = try {
          JSONArray(widgetData.getString("today_rows", "[]") ?: "[]")
        } catch (_: Exception) {
          JSONArray()
        }
        if (rows.length() == 0) {
          views.setTextViewText(R.id.emploi_empty, "Aucun cours aujourd'hui")
          views.setViewVisibility(R.id.emploi_empty, View.VISIBLE)
        } else {
          views.setViewVisibility(R.id.emploi_empty, View.GONE)
        }
        for (i in rowIds.indices) {
          val (rowId, timeId, titleId) = rowIds[i]
          if (i >= rows.length()) {
            views.setViewVisibility(rowId, View.GONE)
            continue
          }
          val row = rows.getJSONObject(i)
          val state = row.optString("state", "upcoming")
          val room = row.optString("room", "")
          val title = row.optString("title", "")
          views.setViewVisibility(rowId, View.VISIBLE)
          views.setTextViewText(timeId, row.optString("time", ""))
          views.setTextViewText(
              titleId,
              when {
                state == "cancelled" -> "$title · ANNULÉ"
                room.isNotEmpty() -> "$title · $room"
                else -> title
              },
          )
          views.setInt(
              rowId,
              "setBackgroundResource",
              if (state == "current") R.drawable.widget_row_current else R.drawable.widget_row_plain,
          )
          views.setTextColor(
              titleId,
              when (state) {
                "cancelled" -> 0xFFEC5FA0.toInt()
                "current" -> 0xFF1C1826.toInt()
                "past" -> 0xFF8A8378.toInt()
                else -> 0xFF000000.toInt() // replaced below by theme colour via tag
              },
          )
          if (state == "upcoming") {
            // Theme-aware text colour: clear the fixed colour by
            // re-applying the layout default through a colour resource.
            views.setTextColor(titleId, context.getColor(R.color.widget_text))
          }
          views.setTextColor(
              timeId,
              when (state) {
                "current" -> 0xFF1C1826.toInt()
                "past" -> 0xFF8A8378.toInt()
                else -> context.getColor(R.color.widget_muted)
              },
          )
          when (row.optString("presence", "")) {
            "present" -> {
              views.setImageViewResource(dotIds[i], R.drawable.widget_dot_green)
              views.setViewVisibility(dotIds[i], View.VISIBLE)
            }
            "absent" -> {
              views.setImageViewResource(dotIds[i], R.drawable.widget_dot_pink)
              views.setViewVisibility(dotIds[i], View.VISIBLE)
            }
            else -> views.setViewVisibility(dotIds[i], View.GONE)
          }
          val day = row.optInt("day", 0)
          views.setOnClickPendingIntent(rowId, launch(context, "moncampus://emploi?day=$day"))
        }
        val extra = widgetData.getInt("today_extra", 0)
        if (extra > 0) {
          views.setTextViewText(R.id.emploi_extra, "+$extra autres")
          views.setViewVisibility(R.id.emploi_extra, View.VISIBLE)
        } else {
          views.setViewVisibility(R.id.emploi_extra, View.GONE)
        }
      }
      applyStale(views, R.id.emploi_stale, widgetData)
      appWidgetManager.updateAppWidget(widgetId, views)
    }
  }
}

class DsWidgetProvider : HomeWidgetProvider() {
  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    appWidgetIds.forEach { widgetId ->
      val views = RemoteViews(context.packageName, R.layout.widget_ds)
      if (!loggedIn(widgetData)) {
        views.setTextViewText(R.id.ds_days, "Mon Campus")
        views.setTextViewText(R.id.ds_title, "Connecte-toi")
        views.setTextViewText(R.id.ds_meta, "")
        views.setOnClickPendingIntent(R.id.ds_root, launch(context, "moncampus://login"))
      } else {
        views.setOnClickPendingIntent(R.id.ds_root, launch(context, "moncampus://examens"))
        val title = widgetData.getString("ds_title", "") ?: ""
        val epoch = widgetData.safeLong("ds_epoch")
        if (title.isEmpty() || epoch <= 0L) {
          views.setTextViewText(R.id.ds_days, "Aucun DS prévu")
          views.setTextViewText(R.id.ds_title, "")
          views.setTextViewText(R.id.ds_meta, "")
        } else {
          val now = System.currentTimeMillis()
          val days = daysBetween(now, epoch)
          views.setTextViewText(
              R.id.ds_days,
              when {
                days <= 0 -> "Aujourd'hui"
                days == 1 -> "Demain"
                else -> "dans $days jours"
              },
          )
          views.setTextViewText(R.id.ds_title, title)
          val room = widgetData.getString("ds_room", "") ?: ""
          val meta = widgetData.getString("ds_meta", "") ?: ""
          views.setTextViewText(R.id.ds_meta, if (room.isEmpty()) meta else "$meta · $room")
        }
      }
      applyStale(views, R.id.ds_stale, widgetData)
      appWidgetManager.updateAppWidget(widgetId, views)
    }
  }
}

class FocusWidgetProvider : HomeWidgetProvider() {
  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    appWidgetIds.forEach { widgetId ->
      val views = RemoteViews(context.packageName, R.layout.widget_focus)
      if (!loggedIn(widgetData)) {
        views.setTextViewText(R.id.focus_title, "MON CAMPUS")
        views.setTextViewText(R.id.focus_time, "--:--")
        views.setTextViewText(R.id.focus_meta, "Connecte-toi")
        views.setTextViewText(R.id.music_title, "")
        views.setTextViewText(R.id.music_artist, "")
        views.setOnClickPendingIntent(R.id.focus_root, launch(context, "moncampus://login"))
      } else {
        views.setOnClickPendingIntent(R.id.focus_root, launch(context, "moncampus://focus"))
        val running = widgetData.getBoolean("focus_running", false)
        val phase = widgetData.getString("focus_phase", "focus") ?: "focus"
        val subject = widgetData.getString("focus_subject", "") ?: ""
        val endEpoch = widgetData.safeLong("focus_end_epoch")
        val remaining = if (running && endEpoch > 0L) {
          ((endEpoch - System.currentTimeMillis()) / 1000L).coerceAtLeast(0L)
        } else {
          widgetData.getInt("focus_remaining", 25 * 60).toLong()
        }
        val mm = (remaining / 60).toString().padStart(2, '0')
        val ss = (remaining % 60).toString().padStart(2, '0')
        views.setTextViewText(
            R.id.focus_title, if (phase != "focus") "PAUSE" else "FOCUS")
        views.setTextViewText(R.id.focus_time, "$mm:$ss")
        views.setTextViewText(
            R.id.focus_meta,
            when {
              subject.isNotEmpty() -> subject
              running -> "restantes"
              else -> "ابدا جلسة"
            },
        )
        views.setImageViewResource(
            R.id.focus_button_icon,
            if (running) R.drawable.widget_ic_toggle_pause else R.drawable.widget_ic_toggle_play,
        )
        views.setOnClickPendingIntent(
            R.id.focus_button,
            HomeWidgetBackgroundIntent.getBroadcast(
                context, Uri.parse("moncampus://focus-toggle")),
        )

        val musicTitle = widgetData.getString("music_title", "") ?: ""
        val musicArtist = widgetData.getString("music_artist", "") ?: ""
        val playing = widgetData.getBoolean("music_playing", false)
        views.setTextViewText(
            R.id.music_title, if (musicTitle.isEmpty()) "Musique" else musicTitle)
        views.setTextViewText(
            R.id.music_artist,
            if (musicArtist.isEmpty()) "offline" else "$musicArtist · offline")
        views.setImageViewResource(
            R.id.music_play_icon,
            if (playing) R.drawable.widget_ic_pause else R.drawable.widget_ic_play,
        )
        val coverPath = widgetData.getString("music_cover", "") ?: ""
        val coverFile = if (coverPath.isEmpty()) null else File(coverPath)
        if (coverFile != null && coverFile.exists()) {
          try {
            val bitmap = BitmapFactory.decodeFile(coverFile.absolutePath)
            if (bitmap != null) {
              views.setImageViewBitmap(R.id.music_cover, bitmap)
            } else {
              views.setImageViewResource(R.id.music_cover, R.drawable.widget_cover_placeholder)
            }
          } catch (_: Exception) {
            views.setImageViewResource(R.id.music_cover, R.drawable.widget_cover_placeholder)
          }
        } else {
          views.setImageViewResource(R.id.music_cover, R.drawable.widget_cover_placeholder)
        }
        views.setOnClickPendingIntent(
            R.id.music_prev, mediaButton(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS, 11))
        views.setOnClickPendingIntent(
            R.id.music_play, mediaButton(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, 12))
        views.setOnClickPendingIntent(
            R.id.music_next, mediaButton(context, KeyEvent.KEYCODE_MEDIA_NEXT, 13))
      }
      applyStale(views, R.id.focus_stale, widgetData)
      appWidgetManager.updateAppWidget(widgetId, views)
    }
  }

  /** Drive the existing audio_service media session, like the
   * notification / headset buttons do. */
  private fun mediaButton(context: Context, keyCode: Int, requestCode: Int): PendingIntent {
    val intent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
      component = ComponentName(
          context.packageName, "com.ryanheise.audioservice.MediaButtonReceiver")
      putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
    }
    return PendingIntent.getBroadcast(
        context,
        requestCode,
        intent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
  }
}

private fun startOfDay(epoch: Long): Long {
  val cal = Calendar.getInstance()
  cal.timeInMillis = epoch
  cal.set(Calendar.HOUR_OF_DAY, 0)
  cal.set(Calendar.MINUTE, 0)
  cal.set(Calendar.SECOND, 0)
  cal.set(Calendar.MILLISECOND, 0)
  return cal.timeInMillis
}

private fun daysBetween(fromEpoch: Long, toEpoch: Long): Int =
    ((startOfDay(toEpoch) - startOfDay(fromEpoch)) / (24L * 60L * 60L * 1000L)).toInt()

private fun isTomorrow(epoch: Long): Boolean =
    daysBetween(System.currentTimeMillis(), epoch) == 1
