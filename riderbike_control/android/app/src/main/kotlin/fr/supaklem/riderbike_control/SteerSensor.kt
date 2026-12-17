// RiderBike Control — angle du guidon d'après le gyroscope du téléphone fixé au guidon (0.6.0).
// Licence GPL v3.
//
// Vitesse de rotation autour de la verticale = gyroscope · gravité (repère du téléphone), donc
// indépendante de la façon dont le téléphone est fixé. Intégrée en degrés (positif = guidon tourné
// à droite), avec un lent retour vers 0 (constante de 30 s) contre la dérive ; « Recentrer » remet
// à 0.
package fr.supaklem.riderbike_control

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import kotlin.math.exp
import kotlin.math.sqrt

object SteerSensor : SensorEventListener {
    private var sm: SensorManager? = null
    private val up = FloatArray(3)
    private var hasUp = false
    private var last = 0L

    @Volatile var angle = 0.0
        private set
    @Volatile var running = false
        private set

    fun start(ctx: Context): Boolean {
        if (running) return true
        val m = ctx.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val gyro = m.getDefaultSensor(Sensor.TYPE_GYROSCOPE) ?: return false
        val grav = m.getDefaultSensor(Sensor.TYPE_GRAVITY) ?: m.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return false
        m.registerListener(this, gyro, SensorManager.SENSOR_DELAY_GAME)
        m.registerListener(this, grav, SensorManager.SENSOR_DELAY_GAME)
        sm = m
        last = 0L
        hasUp = false
        angle = 0.0
        running = true
        return true
    }

    fun stop() {
        sm?.unregisterListener(this)
        sm = null
        running = false
    }

    fun recenter() {
        angle = 0.0
    }

    override fun onSensorChanged(e: SensorEvent) {
        when (e.sensor.type) {
            Sensor.TYPE_GRAVITY, Sensor.TYPE_ACCELEROMETER -> {
                // Vers le haut ; l'accéléromètre de repli est lissé.
                val k = if (e.sensor.type == Sensor.TYPE_GRAVITY || !hasUp) 1f else 0.05f
                for (i in 0..2) up[i] += (e.values[i] - up[i]) * k
                hasUp = true
            }
            Sensor.TYPE_GYROSCOPE -> {
                if (last != 0L && hasUp) {
                    val dt = (e.timestamp - last) / 1e9
                    if (dt > 0 && dt < 0.2) {
                        val n = sqrt(up[0] * up[0] + up[1] * up[1] + up[2] * up[2])
                        if (n > 1f) {
                            val rate = (e.values[0] * up[0] + e.values[1] * up[1] + e.values[2] * up[2]) / n
                            // Rotation vers la gauche (sens direct vu d'en haut) = positive : guidon à droite = négative.
                            angle = (angle - Math.toDegrees(rate * dt)) * exp(-dt / 30.0)
                        }
                    }
                }
                last = e.timestamp
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
}
