package com.ranzhi.ranzhi_app

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONObject
import java.io.File
import java.util.Calendar

/**
 * 时光记 · 本地拍照提醒。
 * 用 AlarmManager 单次唤醒 + 触发后自行续订下一次，不依赖第三方通知插件；
 * 手机重启或 App 覆盖安装后由 BootReceiver 读 moments.json 重新排程。
 */
object MomentReminderScheduler {
    const val ACTION_REMIND = "com.ranzhi.ranzhi_app.MOMENT_REMIND"
    const val CHANNEL_ID = "moments_reminder"
    const val EXTRA_ID = "id"
    const val EXTRA_TITLE = "title"
    const val EXTRA_BODY = "body"
    const val EXTRA_HOUR = "hour"
    const val EXTRA_MINUTE = "minute"
    const val EXTRA_MODE = "mode"
    const val EXTRA_EVERY_DAYS = "everyDays"
    const val EXTRA_WEEKDAY = "weekday"
    // 点通知时带给 MainActivity 的主题 id，用于直达对应主题页。
    const val EXTRA_OPEN_THEME = "momentThemeId"

    private fun requestCode(id: String): Int = id.hashCode() and 0x7fffffff

    /** 计算下一次触发时间：mode 0 每 everyDays 天，mode 1 每周 weekday（1=周一…7=周日）。 */
    fun nextTriggerMillis(
        nowMillis: Long,
        hour: Int,
        minute: Int,
        mode: Int,
        everyDays: Int,
        weekday: Int,
    ): Long {
        val now = Calendar.getInstance().apply { timeInMillis = nowMillis }
        val target = Calendar.getInstance().apply {
            timeInMillis = nowMillis
            set(Calendar.HOUR_OF_DAY, hour.coerceIn(0, 23))
            set(Calendar.MINUTE, minute.coerceIn(0, 59))
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        if (mode == 1) {
            // Dart: 1=周一 … 7=周日；Calendar: SUNDAY=1, MONDAY=2 … SATURDAY=7
            val calDow = if (weekday.coerceIn(1, 7) == 7) Calendar.SUNDAY else weekday + 1
            var guard = 0
            while ((target.get(Calendar.DAY_OF_WEEK) != calDow || !target.after(now)) && guard < 14) {
                target.add(Calendar.DAY_OF_YEAR, 1)
                guard++
            }
        } else {
            val days = everyDays.coerceIn(1, 30)
            if (!target.after(now)) target.add(Calendar.DAY_OF_YEAR, days)
        }
        return target.timeInMillis
    }

    private fun pendingIntent(
        context: Context,
        id: String,
        title: String,
        body: String,
        hour: Int,
        minute: Int,
        mode: Int,
        everyDays: Int,
        weekday: Int,
    ): PendingIntent {
        val intent = Intent(context, ReminderReceiver::class.java).apply {
            action = ACTION_REMIND
            putExtra(EXTRA_ID, id)
            putExtra(EXTRA_TITLE, title)
            putExtra(EXTRA_BODY, body)
            putExtra(EXTRA_HOUR, hour)
            putExtra(EXTRA_MINUTE, minute)
            putExtra(EXTRA_MODE, mode)
            putExtra(EXTRA_EVERY_DAYS, everyDays)
            putExtra(EXTRA_WEEKDAY, weekday)
        }
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags = flags or PendingIntent.FLAG_IMMUTABLE
        }
        return PendingIntent.getBroadcast(context, requestCode(id), intent, flags)
    }

    fun schedule(
        context: Context,
        id: String,
        title: String,
        body: String,
        hour: Int,
        minute: Int,
        mode: Int,
        everyDays: Int,
        weekday: Int,
        fromMillis: Long = System.currentTimeMillis(),
    ) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val trigger = nextTriggerMillis(fromMillis, hour, minute, mode, everyDays, weekday)
        val pi = pendingIntent(context, id, title, body, hour, minute, mode, everyDays, weekday)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                // setAndAllowWhileIdle：不需要精确闹钟权限，低电耗模式下也能大致按时触发。
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, trigger, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, trigger, pi)
            }
        } catch (_: SecurityException) {
            // 个别 ROM 限制后台闹钟时静默失败，不崩溃。
        }
    }

    fun cancel(context: Context, id: String) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(context, ReminderReceiver::class.java).apply { action = ACTION_REMIND }
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags = flags or PendingIntent.FLAG_IMMUTABLE
        }
        val pi = PendingIntent.getBroadcast(context, requestCode(id), intent, flags)
        am.cancel(pi)
        pi.cancel()
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(requestCode(id))
        } catch (_: Exception) {
        }
    }

    /** 读 moments.json 重新排程所有开启提醒的正常主题（重启/更新后调用）。 */
    fun rescheduleFromIndex(context: Context) {
        try {
            val file = File(context.filesDir, "moments/moments.json")
            if (!file.exists()) return
            val root = JSONObject(file.readText())
            val themes = root.optJSONArray("themes") ?: return
            for (i in 0 until themes.length()) {
                val t = themes.optJSONObject(i) ?: continue
                if (!t.isNull("deletedAt")) continue
                val r = t.optJSONObject("reminder") ?: continue
                if (!r.optBoolean("enabled", true)) continue
                val id = t.optString("id", "")
                val name = t.optString("name", "时光记").ifBlank { "时光记" }
                if (id.isBlank()) continue
                schedule(
                    context = context,
                    id = id,
                    title = "时光记 · $name",
                    body = "该给「$name」拍一张啦，记录今天的变化",
                    hour = r.optInt("hour", 9),
                    minute = r.optInt("minute", 0),
                    mode = r.optInt("mode", 0),
                    everyDays = r.optInt("everyDays", 3),
                    weekday = r.optInt("weekday", 1),
                )
            }
        } catch (_: Exception) {
            // 索引损坏时跳过，下次打开 App 保存提醒会重新排程。
        }
    }

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "时光记 · 拍照提醒",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ).apply {
                    description = "按主题设置的定时拍照提醒"
                }
                nm.createNotificationChannel(channel)
            }
        }
    }

    @Suppress("DEPRECATION")
    fun showNotification(context: Context, id: String, title: String, body: String) {
        ensureChannel(context)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        // 点击通知直接打开 MainActivity，并带上主题 id（MainActivity 为 singleTop，
        // 已在前台时会走 onNewIntent 交给 Flutter 跳到对应主题页）。
        val open = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_OPEN_THEME, id)
        }
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags = flags or PendingIntent.FLAG_IMMUTABLE
        }
        val contentIntent = PendingIntent.getActivity(context, requestCode(id), open, flags)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            Notification.Builder(context)
        }
        builder.setSmallIcon(R.drawable.ic_stat_moment)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setDefaults(Notification.DEFAULT_ALL)
        builder.setContentIntent(contentIntent)
        try {
            nm.notify(requestCode(id), builder.build())
        } catch (_: SecurityException) {
            // 用户关闭通知权限后静默失败。
        }
    }
}

/** 提醒触发：弹通知并续订下一次。 */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent == null) return
        if (intent.action != MomentReminderScheduler.ACTION_REMIND) return
        val id = intent.getStringExtra(MomentReminderScheduler.EXTRA_ID) ?: return
        val title = intent.getStringExtra(MomentReminderScheduler.EXTRA_TITLE) ?: "时光记"
        val body = intent.getStringExtra(MomentReminderScheduler.EXTRA_BODY) ?: "该拍照啦"
        val hour = intent.getIntExtra(MomentReminderScheduler.EXTRA_HOUR, 9)
        val minute = intent.getIntExtra(MomentReminderScheduler.EXTRA_MINUTE, 0)
        val mode = intent.getIntExtra(MomentReminderScheduler.EXTRA_MODE, 0)
        val everyDays = intent.getIntExtra(MomentReminderScheduler.EXTRA_EVERY_DAYS, 3)
        val weekday = intent.getIntExtra(MomentReminderScheduler.EXTRA_WEEKDAY, 1)
        MomentReminderScheduler.showNotification(context, id, title, body)
        // 续订下一次（+1 秒起算，避免刚触发又立刻满足“还没到点”判断）。
        MomentReminderScheduler.schedule(
            context = context,
            id = id,
            title = title,
            body = body,
            hour = hour,
            minute = minute,
            mode = mode,
            everyDays = everyDays,
            weekday = weekday,
            fromMillis = System.currentTimeMillis() + 1000L,
        )
    }
}

/** 手机重启 / App 更新后恢复所有拍照提醒。 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            MomentReminderScheduler.rescheduleFromIndex(context)
        }
    }
}
