package com.dingo.duel

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.app.ActivityManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import android.view.Display
import android.view.MotionEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Kept in the repo so its package stays com.dingo.duel (the applicationId
// registered on Google Play). Native channels go here when the app needs them.
class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        preferFastestRefreshRate()
        makeNotificationChannel()
    }

    // The channel Duel's notifications arrive on (invites, friends, your
    // turn): named in AndroidManifest.xml and by the referee (FcmPusher).
    private fun makeNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val channel = NotificationChannel("duel", "Friends and games", NotificationManager.IMPORTANCE_HIGH)
        channel.description = "Invites from friends, new friends, and your turn while you're away"
        manager.createNotificationChannel(channel)
    }

    // Asked again whenever the app comes back: some phones drop the request
    // while it's in the background.
    override fun onResume() {
        super.onResume()
        preferFastestRefreshRate()
        clearNotifications()
    }

    // In front: whatever Duel's notifications said ("your turn", an
    // invite) is on screen now, or waiting in Friends. None is left in
    // the shade to say "your turn" after the move.
    private fun clearNotifications() {
        try {
            (getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager)?.cancelAll()
        } catch (e: Exception) {
            // Not worth a crash.
        }
    }

    // Hand or program? A finger's tap comes from the touchscreen, which has
    // a device number and says how big the touch is. One a test robot sends
    // has no device behind it, or the made-up size and pressure of exactly 1.
    private var handTaps = 0
    private var sentTaps = 0

    private fun byHand(e: MotionEvent) =
        e.deviceId > 0 && e.device != null && !(e.size == 1f && e.pressure == 1f && e.touchMajor == 0f)

    override fun dispatchTouchEvent(e: MotionEvent): Boolean {
        if (e.actionMasked == MotionEvent.ACTION_DOWN) {
            val hand = byHand(e)
            if (hand) handTaps++ else sentTaps++
            // (A few, for CI's launch check to read.)
            if (handTaps + sentTaps <= 12) {
                Log.i("Duel", "Duel: tap ${if (hand) "hand" else "sent"} device ${e.deviceId} size ${e.size} pressure ${e.pressure} major ${e.touchMajor}")
            }
        }
        return super.dispatchTouchEvent(e)
    }

    // The debug menu's "Screen" line (Settings, long-press About).
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "duel/display").setMethodCallHandler { call, result ->
            if (call.method != "info") return@setMethodCallHandler result.notImplemented()
            val d = currentDisplay()
            val power = getSystemService(Context.POWER_SERVICE) as? PowerManager
            result.success(
                mapOf(
                    "current" to d?.refreshRate?.toDouble(),
                    "modes" to (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) d?.supportedModes?.map { it.refreshRate.toDouble() } else null),
                    "asked" to fastestMode(d)?.refreshRate?.toDouble(),
                    "powerSaver" to (power?.isPowerSaveMode ?: false),
                    "sdk" to Build.VERSION.SDK_INT,
                ),
            )
        }
        // Google Play's pre-launch report (and any Firebase Test Lab run):
        // a robot taps through the app on test phones. It mustn't sit down
        // at the shared tables, where real people would wait on it.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "duel/device").setMethodCallHandler { call, result ->
            // Settings > Developer, unlocked on this phone: a file of its own,
            // which the backup rules leave out, so it never follows the
            // player to another phone. Clearing the app's data locks it.
            val device = getSharedPreferences("duel_device", Context.MODE_PRIVATE)
            when (call.method) {
                "developer" -> return@setMethodCallHandler result.success(device.getBoolean("developer", false))
                "unlockDeveloper" -> {
                    device.edit().putBoolean("developer", true).apply()
                    return@setMethodCallHandler result.success(null)
                }
                // Asked to show notifications on this phone before? Kept here,
                // not with the account: a backup brings the account back
                // after a reinstall, but Android's permission starts over.
                "wasPushAsked" -> return@setMethodCallHandler result.success(device.getBoolean("pushAsked", false))
                "pushAsked" -> {
                    device.edit().putBoolean("pushAsked", true).apply()
                    return@setMethodCallHandler result.success(null)
                }
                "notificationsOn" -> return@setMethodCallHandler result.success(notificationsOn())
                "notificationSettings" -> {
                    openNotificationSettings()
                    return@setMethodCallHandler result.success(null)
                }
                "touch" -> return@setMethodCallHandler result.success(
                    if (handTaps > 0) "hand" else if (sentTaps > 0) "sent" else null,
                )
                "testLab" -> {}
                else -> return@setMethodCallHandler result.notImplemented()
            }
            val flag = try {
                Settings.System.getString(contentResolver, "firebase.test.lab")
            } catch (e: Exception) {
                null
            }
            // Test Lab's flag, plus Android's own signs of a test harness
            // or an automated tapper.
            val harness = try {
                (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && ActivityManager.isRunningInUserTestHarness()) ||
                    ActivityManager.isUserAMonkey()
            } catch (e: Exception) {
                false
            }
            result.success(flag == "true" || harness)
        }
    }

    // Whether Duel's notifications would show: allowed for the app, and
    // their channel not switched off.
    private fun notificationsOn(): Boolean? {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return null
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return true
        if (!manager.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return manager.getNotificationChannel("duel")?.importance != NotificationManager.IMPORTANCE_NONE
    }

    private fun openNotificationSettings() {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
        }
        try {
            startActivity(intent)
        } catch (e: Exception) {
            // No such page on this phone.
        }
    }

    private fun currentDisplay(): Display? =
        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else null)
            ?: @Suppress("DEPRECATION") windowManager.defaultDisplay

    // The display's fastest mode at its current resolution (90 / 120 Hz).
    private fun fastestMode(d: Display?): Display.Mode? {
        if (d == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return null
        val current = d.mode
        return d.supportedModes
            .filter { it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight }
            .maxByOrNull { it.refreshRate }
    }

    // Many phones keep an app at 60 Hz unless it asks for more: ask for the
    // display's fastest mode, so animations run at the screen's full rate.
    // Android 15+ may also lower an app's rate to save power unless the app
    // opts out (Pixels do this with Smooth Display on): opt out.
    private fun preferFastestRefreshRate() {
        val fastest = fastestMode(currentDisplay()) ?: return
        window.attributes = window.attributes.also {
            it.preferredDisplayModeId = fastest.modeId
            it.preferredRefreshRate = fastest.refreshRate
        }
        if (Build.VERSION.SDK_INT >= 35) {
            try {
                window.javaClass
                    .getMethod("setFrameRatePowerSavingsBalanced", Boolean::class.javaPrimitiveType)
                    .invoke(window, false)
            } catch (e: Exception) {
                // Not on this phone: the mode request above still applies.
            }
        }
    }
}
