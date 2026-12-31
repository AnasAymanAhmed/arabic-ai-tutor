package com.anas.tutor.arabic_ai_tutor

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Keeps an active research run alive while the app is in the background.
 *
 * HyperOS / MIUI freeze a backgrounded process aggressively: without a
 * foreground service the network callbacks and the CPU timers of the research
 * pipeline are suspended as soon as the screen leaves the app. The service
 * holds a partial wake lock and shows a persistent progress notification
 * (`إشعار التقدم المستمر`) until the run finishes or is stopped.
 */
class ResearchForegroundService : Service() {
    companion object {
        const val ACTION_START = "com.anas.tutor.arabic_ai_tutor.action.RESEARCH_START"
        const val ACTION_UPDATE = "com.anas.tutor.arabic_ai_tutor.action.RESEARCH_UPDATE"
        const val ACTION_STOP = "com.anas.tutor.arabic_ai_tutor.action.RESEARCH_STOP"

        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"

        const val CHANNEL_ID = "zakerly_research_progress"
        const val CHANNEL_NAME = "تقدم البحث"
        const val NOTIFICATION_ID = 4210

        private const val DEFAULT_TITLE = "بحث ذاكرلي"
        private const val DEFAULT_TEXT = "خط إنتاج البحث يعمل في الخلفية..."

        fun start(context: Context, title: String?, text: String?) {
            dispatch(context, ACTION_START, title, text)
        }

        fun update(context: Context, title: String?, text: String?) {
            dispatch(context, ACTION_UPDATE, title, text)
        }

        fun stop(context: Context) {
            // `stopService` is not subject to the Android 8+ background-start
            // restriction and always runs `onDestroy`, which releases the wake
            // lock and removes the notification.
            context.stopService(Intent(context, ResearchForegroundService::class.java))
        }

        private fun dispatch(context: Context, action: String, title: String?, text: String?) {
            val intent = Intent(context, ResearchForegroundService::class.java).apply {
                this.action = action
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_TEXT, text)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var lastTitle: String = DEFAULT_TITLE
    private var lastText: String = DEFAULT_TEXT

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
        acquireWakeLock()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopSelf()
                return START_NOT_STICKY
            }
            else -> {
                intent?.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() }?.let {
                    lastTitle = it
                }
                intent?.getStringExtra(EXTRA_TEXT)?.takeIf { it.isNotBlank() }?.let {
                    lastText = it
                }
                startForeground(NOTIFICATION_ID, buildNotification())
            }
        }
        return START_STICKY
    }

    override fun onDestroy() {
        releaseWakeLock()
        super.onDestroy()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "إشعار التقدم المستمر لخط إنتاج البحث"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val contentIntent = launchIntent?.let {
            PendingIntent.getActivity(this, 0, it, flags)
        }
        val icon = applicationInfo.icon
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder
            .setContentTitle(lastTitle)
            .setContentText(lastText)
            .setSmallIcon(icon)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setShowWhen(false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            builder.setColor(0xFF1E3A8A.toInt())
        }
        contentIntent?.let { builder.setContentIntent(it) }
        return builder.build()
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = power.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "zakerly:research",
        ).apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun releaseWakeLock() {
        val lock = wakeLock ?: return
        if (lock.isHeld) lock.release()
        wakeLock = null
    }
}
