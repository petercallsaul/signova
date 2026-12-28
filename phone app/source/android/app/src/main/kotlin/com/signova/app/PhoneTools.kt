package com.signova.app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.security.GeneralSecurityException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Small things only Android itself can do: screen, vibration, volume, files and encryption. */
class PhoneTools(private val activity: Activity, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private companion object {
        const val SAVE_FILE = 73
        const val KEY_NAME = "signova"
        const val CIPHER = "AES/GCM/NoPadding"
        const val IV_LENGTH = 12
    }

    private class Saving(val text: String, val result: MethodChannel.Result)

    private var saving: Saving? = null

    init {
        MethodChannel(messenger, "signova/phone").setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "appFolder" -> result.success(activity.filesDir.path)
            "keepScreenOn" -> {
                keepScreenOn(call.arguments as Boolean)
                result.success(null)
            }
            "vibrate" -> {
                vibrate(call.arguments as Int)
                result.success(null)
            }
            "soundIsOff" -> result.success(soundIsOff())
            "openVoiceSettings" -> {
                openVoiceSettings()
                result.success(null)
            }
            "saveFile" -> saveFile(call.argument<String>("name")!!, call.argument<String>("text")!!, result)
            "lock" -> result.success(lock(call.arguments as String))
            "unlock" -> result.success(unlock(call.arguments as String))
            else -> result.notImplemented()
        }
    }

    private fun keepScreenOn(on: Boolean) {
        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        if (on) activity.window.addFlags(flag) else activity.window.clearFlags(flag)
    }

    @Suppress("DEPRECATION") // for older Android versions
    private fun vibrate(times: Int) {
        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (activity.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        } else {
            activity.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }
        // Wait 0 ms, buzz 50 ms, wait 90 ms, buzz 50 ms ...
        val pattern = LongArray(2 * times) { i -> if (i == 0) 0 else if (i % 2 == 1) 50 else 90 }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createWaveform(pattern, -1))
        } else {
            vibrator.vibrate(pattern, -1)
        }
    }

    private fun soundIsOff(): Boolean {
        val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        return audio.getStreamVolume(AudioManager.STREAM_MUSIC) == 0
    }

    private fun openVoiceSettings() {
        try {
            activity.startActivity(Intent("com.android.settings.TTS_SETTINGS"))
        } catch (_: ActivityNotFoundException) {
            // This phone does not have the screen.
        }
    }

    // ---- saving a file where the user wants it ----

    private fun saveFile(name: String, text: String, result: MethodChannel.Result) {
        saving?.result?.success(false)
        saving = Saving(text, result)
        val where = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("text/csv")
            .putExtra(Intent.EXTRA_TITLE, name)
        try {
            @Suppress("DEPRECATION") // the newer way needs an extra library
            activity.startActivityForResult(where, SAVE_FILE)
        } catch (_: ActivityNotFoundException) {
            onScreenClosed(SAVE_FILE, Activity.RESULT_CANCELED, null)
        }
    }

    fun onScreenClosed(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != SAVE_FILE) return
        val file = saving ?: return
        saving = null
        val place = data?.data
        file.result.success(resultCode == Activity.RESULT_OK && place != null && write(place, file.text))
    }

    private fun write(place: Uri, text: String): Boolean = try {
        val file = activity.contentResolver.openOutputStream(place, "wt") ?: throw IOException()
        file.use { it.write(text.toByteArray()) }
        true
    } catch (_: IOException) {
        false
    }

    // ---- the secret Adafruit IO key ----

    /** Encrypts with a key that stays inside this phone's Keystore. */
    private fun lock(secret: String): String = try {
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.ENCRYPT_MODE, phoneKey())
        Base64.encodeToString(cipher.iv + cipher.doFinal(secret.toByteArray()), Base64.NO_WRAP)
    } catch (_: GeneralSecurityException) {
        ""
    }

    private fun unlock(locked: String): String = try {
        val bytes = Base64.decode(locked, Base64.NO_WRAP)
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.DECRYPT_MODE, phoneKey(), GCMParameterSpec(128, bytes, 0, IV_LENGTH))
        String(cipher.doFinal(bytes, IV_LENGTH, bytes.size - IV_LENGTH))
    } catch (_: GeneralSecurityException) {
        "" // the user has to type the key again
    } catch (_: IllegalArgumentException) {
        "" // damaged text
    }

    private fun phoneKey(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(KEY_NAME, null) as SecretKey?)?.let { return it }
        val use = KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(KEY_NAME, use)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build(),
        )
        return generator.generateKey()
    }
}
