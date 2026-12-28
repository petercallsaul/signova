package com.signova.app

import android.app.Application
import android.speech.tts.TextToSpeech
import android.speech.tts.Voice
import java.io.File
import java.io.IOException
import java.time.Duration
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowMediaPlayer
import org.robolectric.shadows.ShadowTextToSpeech
import org.robolectric.shadows.util.DataSource

/** Runs on the computer, with a simulated Android voice that writes small files instead of sound. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [24, 31, 36])
class SpeechVoiceTest {
    private val app: Application = RuntimeEnvironment.getApplication()
    private val events = Events()
    private val voice = SpeechVoice(app, NoFlutter).also { it.onListen(null, events) }
    private val android get() = shadowOf(ShadowTextToSpeech.getLastTextToSpeechInstance())

    @Before
    fun simulatedPhone() {
        ShadowTextToSpeech.addLanguageAvailability(Locale.US)
        ShadowMediaPlayer.setMediaInfoProvider { ShadowMediaPlayer.MediaInfo(1000, 0) } // every file lasts 1 s
    }

    /** Starts the voice, as far as the moment before Android answers. */
    private fun start() {
        voice.ask("start", 1.0)
        android.simulateSynthesizeToFileResult(TextToSpeech.SUCCESS)
    }

    private fun androidIsReady(status: Int = TextToSpeech.SUCCESS) {
        android.onInitListener.onInit(status)
        idle()
    }

    /** Lets everything happen that was started, also a sound of a few seconds. */
    private fun idle() = shadowOf(app.mainLooper).idleFor(Duration.ofSeconds(5))
    private fun say(id: Int, text: String) = voice.ask("say", mapOf("id" to id, "text" to text)).also { idle() }
    private fun types() = events.all.map { (it as Map<*, *>)["type"] }
    private fun files() = File(app.cacheDir, "speech").walk().filter { it.extension == "wav" }.toList()

    @Test
    fun makesAllFilesInAdvanceAndPlaysThemWithoutAndroidsVoice() {
        start()
        voice.ask("prepare", listOf("Hello", "Water", "Hello"))
        androidIsReady()
        assertEquals(2, files().size)
        say(1, "Water")
        assertEquals(listOf("ready", "started", "ended"), types())
        assertEquals(emptyList<String>(), android.spokenTextList)
        assertEquals(mapOf("type" to "ended", "id" to 1, "worked" to true), events.all.last())
    }

    @Test
    fun speaksDirectlyWithoutAFileAndMakesTheRestAfterwards() {
        start()
        androidIsReady()
        voice.ask("say", mapOf("id" to 7, "text" to "New sentence"))
        voice.ask("prepare", listOf("Hello"))
        assertEquals(0, files().size) // not while speaking
        idle()
        assertEquals(listOf("New sentence"), android.spokenTextList)
        assertEquals(listOf("ready", "started", "ended"), types())
        assertEquals(1, files().size)
    }

    @Test
    fun aSentenceFromBeforeTheVoiceWasReadyIsStillSpoken() {
        start()
        say(1, "Early")
        assertEquals(emptyList<Any>(), types())
        androidIsReady()
        assertEquals(listOf("Early"), android.spokenTextList)
        assertEquals(setOf("ready", "started", "ended"), types().toSet())
    }

    @Test
    fun saysWhenThereIsNoEnglishVoice() {
        ShadowTextToSpeech.reset()
        start()
        androidIsReady()
        say(1, "Hello")
        assertEquals(listOf("missing", "ended"), types())
        assertEquals(false, (events.all.last() as Map<*, *>)["worked"])
    }

    @Test
    fun prefersAVoiceThatWorksWithoutInternet() {
        fun voice(name: String, internet: Boolean) =
            Voice(name, Locale.US, Voice.QUALITY_HIGH, Voice.LATENCY_NORMAL, internet, emptySet())
        ShadowTextToSpeech.addVoice(voice("online", true))
        ShadowTextToSpeech.addVoice(voice("offline", false))
        start()
        android.setVoiceForTest(voice("online", true))
        androidIsReady()
        assertEquals("offline", android.currentVoice.name)
        assertEquals(true, (events.all.single() as Map<*, *>)["offline"])
    }

    @Test
    fun aNewSpeedGetsNewFiles() {
        start()
        voice.ask("prepare", listOf("Hello"))
        androidIsReady()
        voice.ask("setSpeed", 1.3)
        voice.ask("prepare", listOf("Hello"))
        idle()
        assertEquals(2, files().size)
        assertTrue(files().any { "1.3" in it.parentFile!!.name })
    }

    @Test
    fun aDamagedFileIsSpokenDirectlyInstead() {
        start()
        voice.ask("prepare", listOf("Hello"))
        androidIsReady()
        val file = files().single()
        file.parentFile!!.mkdirs()
        ShadowMediaPlayer.addException(
            DataSource.toDataSource(file.path),
            IOException("damaged"),
        )
        say(3, "Hello")
        assertEquals(listOf("Hello"), android.spokenTextList)
        assertEquals("ended", types().last())
    }

    @Test
    fun dartHearsTheStateAlsoWhenItListensLater() {
        voice.onCancel(null)
        start()
        androidIsReady()
        voice.onListen(null, events)
        assertEquals(listOf("ready"), types())
    }

    private fun ShadowTextToSpeech.setVoiceForTest(voice: Voice) {
        ShadowTextToSpeech.getLastTextToSpeechInstance().voice = voice
        assertEquals(voice.name, currentVoice.name)
    }
}
