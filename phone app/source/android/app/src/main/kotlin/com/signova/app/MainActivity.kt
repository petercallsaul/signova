package com.signova.app

import android.content.Intent
import android.media.AudioManager
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/** Starts Flutter, and gives it the three things that need Android code. */
class MainActivity : FlutterActivity() {
    private var bluetooth: GloveBluetooth? = null
    private var voice: SpeechVoice? = null
    private var phone: PhoneTools? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // The volume buttons change the speech, also while nothing is being said.
        volumeControlStream = AudioManager.STREAM_MUSIC
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        bluetooth = GloveBluetooth(this, messenger)
        voice = SpeechVoice(applicationContext, messenger)
        phone = PhoneTools(this, messenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        bluetooth?.close()
        voice?.close()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        bluetooth?.onPermissionAnswer(requestCode, grantResults)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        bluetooth?.onScreenClosed(requestCode, resultCode)
        phone?.onScreenClosed(requestCode, resultCode, data)
    }
}
