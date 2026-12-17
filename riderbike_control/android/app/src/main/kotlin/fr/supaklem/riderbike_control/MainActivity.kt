// RiderBike Control — pont vers les fonctions Android (service, batterie).
// Licence GPL v3.
package fr.supaklem.riderbike_control

import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rbc/system").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "startService" -> {
                        val i = Intent(this, RbForegroundService::class.java)
                        i.putExtra("text", call.argument<String>("text") ?: "Manettes actives")
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                        result.success(true)
                    }
                    "updateService" -> {
                        RbForegroundService.update(this, call.argument<String>("text") ?: "")
                        result.success(true)
                    }
                    "stopService" -> {
                        stopService(Intent(this, RbForegroundService::class.java))
                        result.success(true)
                    }
                    // Nom Bluetooth du téléphone (lecture / remise en place).
                    "btName" -> {
                        val a = (getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter
                        result.success(a?.name)
                    }
                    "setBtName" -> {
                        val a = (getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter
                        result.success(a?.setName(call.argument<String>("name")) ?: false)
                    }
                    "model" -> result.success(Build.MODEL)
                    // Écran gardé allumé pendant une sortie (données reçues de RiderBike).
                    "keepScreenOn" -> {
                        if (call.argument<Boolean>("on") == true) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(true)
                    }
                    // Quitter : arrête le service (et sa notification) puis ferme l'appli.
                    "quit" -> {
                        SteerSensor.stop()
                        stopService(Intent(this, RbForegroundService::class.java))
                        result.success(true)
                        finishAndRemoveTask()
                    }
                    "isIgnoringBattery" -> {
                        val pm = getSystemService(POWER_SERVICE) as PowerManager
                        result.success(pm.isIgnoringBatteryOptimizations(packageName))
                    }
                    "requestIgnoreBattery" -> {
                        val i = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                        i.data = Uri.parse("package:$packageName")
                        startActivity(i)
                        result.success(true)
                    }
                    // Lecture en cours (Spotify) : voir MediaBridge.
                    "mediaAccess" -> result.success(MediaBridge.hasAccess(this))
                    "openMediaAccess" -> { MediaBridge.openAccess(this); result.success(true) }
                    "mediaState" -> result.success(MediaBridge.state(this))
                    "mediaArt" -> result.success(MediaBridge.art(this))
                    "mediaCmd" -> result.success(MediaBridge.command(this, call.argument<String>("cmd") ?: ""))
                    // Guidon (0.6.0) : gyroscope du téléphone fixé au guidon, voir SteerSensor.
                    "steerStart" -> result.success(SteerSensor.start(this))
                    "steerStop" -> { SteerSensor.stop(); result.success(true) }
                    "steerRecenter" -> { SteerSensor.recenter(); result.success(true) }
                    "steerAngle" -> result.success(if (SteerSensor.running) SteerSensor.angle else null)
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("ERR", e.message, null)
            }
        }
    }
}
