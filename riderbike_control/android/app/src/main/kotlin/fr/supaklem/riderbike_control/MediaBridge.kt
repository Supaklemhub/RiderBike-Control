// RiderBike Control — lecture en cours (Spotify ou autre lecteur) via les sessions multimédia Android.
// Aucune clé ni compte : l'utilisateur autorise l'accès aux notifications, Android fournit
// alors les sessions des lecteurs (titre, artiste, pochette, commandes).
// Licence GPL v3.
package fr.supaklem.riderbike_control

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.SystemClock
import android.provider.Settings
import android.service.notification.NotificationListenerService
import java.io.ByteArrayOutputStream

/** Service vide : sa seule présence permet de lire les sessions multimédia une fois l'accès accordé. */
class MediaListener : NotificationListenerService()

object MediaBridge {
    private const val SPOTIFY = "com.spotify.music"

    fun hasAccess(ctx: Context): Boolean {
        val flat = Settings.Secure.getString(ctx.contentResolver, "enabled_notification_listeners") ?: return false
        return flat.contains(ComponentName(ctx, MediaListener::class.java).flattenToString())
    }

    fun openAccess(ctx: Context) {
        val i = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        ctx.startActivity(i)
    }

    private fun controller(ctx: Context): MediaController? {
        if (!hasAccess(ctx)) return null
        val msm = ctx.getSystemService(Context.MEDIA_SESSION_SERVICE) as MediaSessionManager
        val list = msm.getActiveSessions(ComponentName(ctx, MediaListener::class.java))
        return list.firstOrNull { it.packageName == SPOTIFY }
            ?: list.firstOrNull { it.playbackState?.state == PlaybackState.STATE_PLAYING }
            ?: list.firstOrNull()
    }

    /** État courant : null si rien ne joue ou accès refusé. */
    fun state(ctx: Context): Map<String, Any?>? {
        val c = controller(ctx) ?: return null
        val m = c.metadata
        val ps = c.playbackState
        return mapOf(
            "package" to c.packageName,
            "title" to (m?.getString(MediaMetadata.METADATA_KEY_TITLE) ?: ""),
            "artist" to (m?.getString(MediaMetadata.METADATA_KEY_ARTIST) ?: m?.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST) ?: ""),
            "playing" to (ps?.state == PlaybackState.STATE_PLAYING),
            // La position date de la dernière mise à jour du lecteur : avancée jusqu'à maintenant.
            "position" to (ps?.let {
                val since = if (it.state == PlaybackState.STATE_PLAYING && it.lastPositionUpdateTime > 0) SystemClock.elapsedRealtime() - it.lastPositionUpdateTime else 0L
                it.position + (since * it.playbackSpeed).toLong()
            } ?: 0L),
            "duration" to (m?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L),
        )
    }

    /** Pochette en PNG réduit (demandée seulement quand le titre change). */
    fun art(ctx: Context): ByteArray? {
        val m = controller(ctx)?.metadata ?: return null
        val b = m.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART) ?: m.getBitmap(MediaMetadata.METADATA_KEY_ART) ?: return null
        val s = Bitmap.createScaledBitmap(b, 160, 160 * b.height / maxOf(1, b.width), true)
        val out = ByteArrayOutputStream()
        s.compress(Bitmap.CompressFormat.JPEG, 85, out)
        return out.toByteArray()
    }

    fun command(ctx: Context, cmd: String): Boolean {
        if (cmd == "open") {
            val i = ctx.packageManager.getLaunchIntentForPackage(SPOTIFY) ?: return false
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            ctx.startActivity(i)
            return true
        }
        val t = controller(ctx)?.transportControls ?: return false
        when (cmd) {
            "play" -> t.play()
            "pause" -> t.pause()
            "next" -> t.skipToNext()
            "previous" -> t.skipToPrevious()
            else -> return false
        }
        return true
    }
}
