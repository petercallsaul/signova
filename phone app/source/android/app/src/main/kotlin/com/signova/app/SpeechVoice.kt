package com.signova.app

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale
import java.util.UUID

/**
 * Speaks American English with the phone's own voice.
 *
 * Android needs time to turn a text into sound. So the sentences are turned into sound
 * files in advance, and later only have to be played. A text without a file is spoken
 * directly, which starts a little later.
 */
class SpeechVoice(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private companion object {
        val SPEECH: AudioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        const val FILE_ID = "file"
    }

    private class Speech(val id: Int, val text: String)

    private val main = Handler(Looper.getMainLooper())
    private var events: EventChannel.EventSink? = null

    /** The last "ready" or "missing", for when Dart starts to listen after it. */
    private var lastState: Map<String, Any>? = null

    private var engine: TextToSpeech? = null
    private var engineNumber = 0
    private var ready = false
    private var missing = false
    private var speed = 1f

    private var speech: Speech? = null
    private var player: MediaPlayer? = null

    /** True while Android's voice speaks a text directly, without a file. */
    private var direct = false

    private var wantedFiles = mutableListOf<String>()
    private var makingFileFor: String? = null

    init {
        MethodChannel(messenger, "signova/voice").setMethodCallHandler(this)
        EventChannel(messenger, "signova/voice/events").setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        events = sink
        lastState?.let(sink::success)
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> start((call.arguments as Double).toFloat())
            "say" -> say(Speech(call.argument<Int>("id")!!, call.argument<String>("text")!!))
            "setSpeed" -> setSpeed((call.arguments as Double).toFloat())
            "prepare" -> {
                wantedFiles = (call.arguments as List<*>).filterIsInstance<String>().toMutableList()
                makeNextFile()
            }
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    // ---- starting the voice ----

    private fun start(newSpeed: Float) {
        speed = newSpeed
        ready = false
        missing = false
        makingFileFor = null
        engine?.shutdown()
        val number = ++engineNumber
        engine = TextToSpeech(context) { status ->
            main.post { if (number == engineNumber) onStarted(status) }
        }
    }

    private fun onStarted(status: Int) {
        val engine = engine ?: return
        if (status != TextToSpeech.SUCCESS || !chooseEnglish(engine)) {
            missing = true
            lastState = mapOf("type" to "missing")
            speech?.let { finished(it.id, worked = false) }
        } else {
            ready = true
            engine.setSpeechRate(speed)
            engine.setAudioAttributes(SPEECH)
            engine.setOnUtteranceProgressListener(listener)
            lastState = mapOf("type" to "ready", "offline" to worksOffline(engine.voice))
            speech?.let(::say) // asked for while the voice was still starting
            makeNextFile()
        }
        events?.success(lastState)
    }

    /** Keeps the voice the user chose in Android, unless it needs the internet and another does not. */
    private fun chooseEnglish(engine: TextToSpeech): Boolean {
        val answer = engine.setLanguage(Locale.US)
        if (answer == TextToSpeech.LANG_MISSING_DATA || answer == TextToSpeech.LANG_NOT_SUPPORTED) return false
        if (!worksOffline(engine.voice)) {
            engine.voices.orEmpty()
                .filter { it.locale == Locale.US && worksOffline(it) }
                .maxByOrNull { it.quality }
                ?.let { engine.voice = it }
        }
        return true
    }

    private fun worksOffline(voice: Voice?) = voice == null ||
        !voice.isNetworkConnectionRequired &&
        TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in voice.features.orEmpty()

    private fun setSpeed(newSpeed: Float) {
        speed = newSpeed
        engine?.setSpeechRate(newSpeed)
    }

    // ---- speaking ----

    private fun say(next: Speech) {
        stopSpeaking()
        speech = next
        if (missing) return finished(next.id, worked = false)
        if (!ready) return // onStarted() will say it
        val file = fileFor(next.text)
        if (file.exists() && play(next.id, file)) return
        direct = true
        val answer = engine?.speak(next.text, TextToSpeech.QUEUE_FLUSH, null, next.id.toString())
        if (answer != TextToSpeech.SUCCESS) finished(next.id, worked = false)
    }

    private fun play(id: Int, file: File): Boolean = try {
        player = MediaPlayer().apply {
            setAudioAttributes(SPEECH)
            setDataSource(file.path)
            setOnCompletionListener { finished(id, worked = true) }
            setOnErrorListener { _, _, _ -> finished(id, worked = false); true }
            prepare()
            start()
        }
        events?.success(mapOf("type" to "started", "id" to id))
        true
    } catch (_: Exception) {
        file.delete() // damaged: speak directly now, and make it again later
        releasePlayer()
        false
    }

    private fun finished(id: Int, worked: Boolean) {
        if (speech?.id != id) return
        speech = null
        direct = false
        releasePlayer()
        events?.success(mapOf("type" to "ended", "id" to id, "worked" to worked))
        makeNextFile()
    }

    private fun stopSpeaking() {
        speech = null
        if (direct) engine?.stop()
        direct = false
        releasePlayer()
    }

    private fun releasePlayer() {
        player?.release()
        player = null
    }

    // ---- making sound files in advance ----

    /** Every voice and speed has its own folder, because the sound is different. */
    private fun folder(): File {
        val voice = engine?.voice?.name ?: "voice"
        return File(context.cacheDir, "speech/$voice-$speed")
    }

    private fun fileFor(text: String) = File(folder(), "${UUID.nameUUIDFromBytes(text.toByteArray())}.wav")

    /** Makes one file at a time, and waits while a text is spoken directly. */
    private fun makeNextFile() {
        if (!ready || direct || makingFileFor != null) return
        val text = wantedFiles.firstOrNull { !fileFor(it).exists() } ?: return
        folder().mkdirs()
        makingFileFor = text
        val answer = engine?.synthesizeToFile(text, null, unfinished(), FILE_ID)
        if (answer != TextToSpeech.SUCCESS) onFileEnded(made = false)
    }

    private fun unfinished() = File(folder(), "unfinished")

    private fun onFileEnded(made: Boolean) {
        val text = makingFileFor ?: return
        makingFileFor = null
        if (!made || !unfinished().renameTo(fileFor(text))) wantedFiles.remove(text)
        makeNextFile()
    }

    /** Android calls this from another thread. */
    private val listener = object : UtteranceProgressListener() {
        override fun onStart(id: String) {
            if (id != FILE_ID) main.post { events?.success(mapOf("type" to "started", "id" to id.toInt())) }
        }

        override fun onDone(id: String) = ended(id, worked = true)

        override fun onError(id: String, errorCode: Int) = ended(id, worked = false)

        @Deprecated("Old Android versions call this one")
        override fun onError(id: String) = ended(id, worked = false)

        override fun onStop(id: String, interrupted: Boolean) {
            main.post {
                // Speaking directly pushed the file aside: it is made again afterwards.
                if (id == FILE_ID) makingFileFor = null else finished(id.toInt(), worked = false)
            }
        }

        private fun ended(id: String, worked: Boolean) {
            main.post { if (id == FILE_ID) onFileEnded(worked) else finished(id.toInt(), worked) }
        }
    }

    fun close() {
        stopSpeaking()
        engineNumber++
        engine?.shutdown()
        engine = null
        ready = false
    }
}
