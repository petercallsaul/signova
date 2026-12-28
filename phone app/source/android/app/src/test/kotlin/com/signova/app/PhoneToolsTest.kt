package com.signova.app

import android.app.Activity
import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Vibrator
import android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
import java.io.ByteArrayOutputStream
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [24, 31, 36])
class PhoneToolsTest {
    private val activity: Activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    private val phone = PhoneTools(activity, NoFlutter)

    @Test
    fun keepsTheScreenOnAndLetsItSleepAgain() {
        phone.ask("keepScreenOn", true)
        assertEquals(FLAG_KEEP_SCREEN_ON, activity.window.attributes.flags and FLAG_KEEP_SCREEN_ON)
        phone.ask("keepScreenOn", false)
        assertEquals(0, activity.window.attributes.flags and FLAG_KEEP_SCREEN_ON)
    }

    @Test
    fun buzzesOncePerWord() {
        phone.ask("vibrate", 1)
        val vibrator = shadowOf(activity.getSystemService(Vibrator::class.java))
        assertArrayEquals(longArrayOf(0, 50), vibrator.pattern)
        phone.ask("vibrate", 2)
        assertArrayEquals(longArrayOf(0, 50, 90, 50), vibrator.pattern)
    }

    @Test
    fun knowsWhenTheVolumeIsOff() {
        val audio = activity.getSystemService(AudioManager::class.java)
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, 5, 0)
        assertEquals(false, phone.ask("soundIsOff").value)
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, 0, 0)
        assertEquals(true, phone.ask("soundIsOff").value)
    }

    @Test
    fun savesTheTableWhereTheUserWants() {
        val place = Uri.parse("content://test/table.csv")
        val written = ByteArrayOutputStream()
        shadowOf(activity.contentResolver).registerOutputStream(place, written)
        val answer = phone.ask("saveFile", mapOf("name" to "table.csv", "text" to "a,b\r\n"))
        val screen = shadowOf(activity).nextStartedActivityForResult
        assertEquals(Intent.ACTION_CREATE_DOCUMENT, screen.intent.action)
        assertEquals("table.csv", screen.intent.getStringExtra(Intent.EXTRA_TITLE))
        assertEquals(0, answer.answered)
        phone.onScreenClosed(screen.requestCode, Activity.RESULT_OK, Intent().setData(place))
        assertEquals(true, answer.value)
        assertEquals("a,b\r\n", written.toString())
    }

    @Test
    fun goingBackSavesNothing() {
        val answer = phone.ask("saveFile", mapOf("name" to "table.csv", "text" to "a"))
        phone.onScreenClosed(shadowOf(activity).nextStartedActivityForResult.requestCode, Activity.RESULT_CANCELED, null)
        assertEquals(false, answer.value)
    }

    @Test
    fun damagedSecretsDoNotStopTheApp() {
        assertEquals("", phone.ask("unlock", "%%%").value)
        assertEquals("", phone.ask("unlock", "").value)
    }
}
