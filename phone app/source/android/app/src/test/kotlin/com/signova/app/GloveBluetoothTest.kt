package com.signova.app

import android.Manifest.permission.BLUETOOTH_CONNECT
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.pm.PackageManager.PERMISSION_DENIED
import android.content.pm.PackageManager.PERMISSION_GRANTED
import android.os.Build
import android.os.ParcelUuid
import android.provider.Settings
import java.util.Collections
import java.util.UUID
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements
import org.robolectric.shadow.api.Shadow
import org.robolectric.shadows.ShadowBluetoothDevice

private const val HC05 = "98:D3:31:00:00:01"

/** An HC-05 that the tests can switch on and off. */
@Implements(BluetoothDevice::class)
class SimulatedHc05 : ShadowBluetoothDevice() {
    companion object {
        /** The way to connect that this one accepts. Null: it is switched off. */
        var accepts: String? = "secure"
        val tried: MutableList<String> = Collections.synchronizedList(mutableListOf())
        val sockets: MutableList<BluetoothSocket> = Collections.synchronizedList(mutableListOf())

        fun send(text: String, socket: BluetoothSocket = sockets.last()) =
            shadowOf(socket).inputStreamFeeder.run { write(text.toByteArray()); flush() }

        fun switchOff() = shadowOf(sockets.last()).inputStreamFeeder.close()
    }

    private fun socket(way: String): BluetoothSocket {
        tried += way
        val socket = Shadow.newInstanceOf(BluetoothSocket::class.java)
        if (way == accepts) sockets += socket else socket.close() // a closed socket refuses to connect
        return socket
    }

    @Implementation
    public override fun createRfcommSocketToServiceRecord(uuid: UUID): BluetoothSocket = socket("secure")

    @Implementation
    fun createInsecureRfcommSocketToServiceRecord(uuid: UUID): BluetoothSocket = socket("insecure")

    @Implementation
    fun createRfcommSocket(channel: Int): BluetoothSocket = socket("channel $channel")
}

/** Runs on the computer, with a simulated Android 7, 12 and 16. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [24, 31, 36], shadows = [SimulatedHc05::class])
class GloveBluetoothTest {
    private lateinit var activity: Activity
    private lateinit var adapter: BluetoothAdapter
    private lateinit var bluetooth: GloveBluetooth
    private val events = Events()
    private val asksPermission = Build.VERSION.SDK_INT >= 31

    @Before
    fun start() {
        SimulatedHc05.accepts = "secure"
        SimulatedHc05.tried.clear()
        SimulatedHc05.sockets.clear()
        activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        shadowOf(activity.application).grantPermissions(BLUETOOTH_CONNECT)
        adapter = activity.getSystemService(BluetoothManager::class.java).adapter
        shadowOf(adapter).setEnabled(true)
        val hc05 = adapter.getRemoteDevice(HC05)
        shadowOf(hc05).setName("HC-05")
        shadowOf(hc05).setUuids(arrayOf(ParcelUuid.fromString("00001101-0000-1000-8000-00805F9B34FB")))
        shadowOf(adapter).setBondedDevices(setOf(hc05, adapter.getRemoteDevice("11:22:33:44:55:66")))
        bluetooth = GloveBluetooth(activity, NoFlutter)
        bluetooth.onListen(null, events)
    }

    @After
    fun stop() {
        bluetooth.close()
        SimulatedHc05.sockets.forEach { shadowOf(it).inputStreamFeeder.close() }
    }

    /** Android's permission question is also a screen, so look at all of them. */
    private fun settingsWereOpened() = generateSequence { shadowOf(activity).nextStartedActivity }
        .any { it.action == Settings.ACTION_APPLICATION_DETAILS_SETTINGS }

    private fun received() = events.all.map { if (it is ByteArray) String(it) else it }

    @Test
    fun listsThePairedDevices() {
        val rows = (bluetooth.ask("pairedDevices").value as List<*>).map { it as Map<*, *> }
        assertEquals(mapOf("name" to "HC-05", "address" to HC05, "serial" to true), rows[0])
        assertEquals("11:22:33:44:55:66", rows[1]["name"]) // a device without a name
        assertEquals(false, rows[1]["serial"])
    }

    @Test
    fun knowsWhatIsMissing() {
        assertEquals("ready", bluetooth.ask("state").value)
        shadowOf(adapter).setEnabled(false)
        assertEquals("off", bluetooth.ask("state").value)
        shadowOf(activity.application).denyPermissions(BLUETOOTH_CONNECT)
        assertEquals(if (asksPermission) "noPermission" else "off", bluetooth.ask("state").value)
        assertEquals(emptyList<Any>(), bluetooth.ask("pairedDevices").value)
    }

    @Test
    fun asksForThePermissionOnlyWhereAndroidNeedsIt() {
        shadowOf(activity.application).denyPermissions(BLUETOOTH_CONNECT)
        val first = bluetooth.ask("askPermission")
        if (!asksPermission) return assertEquals(true, first.value)
        assertEquals(0, first.answered) // waits for the user
        assertEquals(BLUETOOTH_CONNECT, shadowOf(activity).lastRequestedPermission.requestedPermissions.single())
        val code = shadowOf(activity).lastRequestedPermission.requestCode
        val android = shadowOf(activity.packageManager)
        android.setShouldShowRequestPermissionRationale(BLUETOOTH_CONNECT, true)
        bluetooth.onPermissionAnswer(code, intArrayOf(PERMISSION_DENIED))
        assertEquals(false, first.value)
        assertFalse(settingsWereOpened()) // Android can still ask again
        android.setShouldShowRequestPermissionRationale(BLUETOOTH_CONNECT, false)
        bluetooth.ask("askPermission")
        bluetooth.onPermissionAnswer(code, intArrayOf(PERMISSION_DENIED))
        assertTrue(settingsWereOpened())
        val second = bluetooth.ask("askPermission")
        bluetooth.onPermissionAnswer(code, intArrayOf(PERMISSION_GRANTED))
        assertEquals(true, second.value)
        bluetooth.onPermissionAnswer(code, intArrayOf(PERMISSION_GRANTED))
        assertEquals(1, second.answered)
    }

    @Test
    fun asksToSwitchBluetoothOn() {
        val answer = bluetooth.ask("askTurnOn")
        val screen = shadowOf(activity).nextStartedActivityForResult
        assertEquals(BluetoothAdapter.ACTION_REQUEST_ENABLE, screen.intent.action)
        bluetooth.onScreenClosed(screen.requestCode, Activity.RESULT_OK)
        assertEquals(true, answer.value)
    }

    @Test
    fun handsOverEveryByteAndTellsWhenTheGloveIsGone() {
        bluetooth.ask("open", HC05)
        until { events.all.size == 1 }
        SimulatedHc05.send("WORD:WATER:97:0.900\n")
        until { events.all.size == 2 }
        SimulatedHc05.send("BAT:3.92\n")
        until { events.all.size == 3 }
        SimulatedHc05.switchOff()
        until { events.all.size == 4 }
        assertEquals(listOf("opened", "WORD:WATER:97:0.900\n", "BAT:3.92\n", "closed"), received())
        assertEquals(listOf("secure"), SimulatedHc05.tried)
    }

    @Test
    fun triesThreeWaysToConnect() {
        SimulatedHc05.accepts = "channel 1"
        bluetooth.ask("open", HC05)
        until { events.all.isNotEmpty() }
        assertEquals(listOf<Any?>("opened"), events.all)
        assertEquals(listOf("secure", "insecure", "channel 1"), SimulatedHc05.tried)
    }

    @Test
    fun tellsWhenTheGloveDoesNotAnswerAndCanTryAgain() {
        SimulatedHc05.accepts = null
        bluetooth.ask("open", HC05)
        until { events.all.isNotEmpty() }
        assertEquals(listOf<Any?>("closed"), events.all)
        SimulatedHc05.accepts = "secure"
        bluetooth.ask("open", HC05)
        until { events.all.size == 2 }
        assertEquals(listOf<Any?>("closed", "opened"), events.all)
    }

    @Test
    fun anOldConnectionCannotDisturbTheNewOne() {
        bluetooth.ask("open", HC05)
        until { events.all.size == 1 }
        val old = SimulatedHc05.sockets.last()
        bluetooth.ask("open", HC05)
        until { events.all.size == 2 }
        SimulatedHc05.send("OLD\n", old)
        shadowOf(old).inputStreamFeeder.close()
        SimulatedHc05.send("NEW\n")
        until { events.all.size == 3 }
        Thread.sleep(50)
        until { true }
        assertEquals(listOf("opened", "opened", "NEW\n"), received())
        assertTrue(SimulatedHc05.sockets.size == 2)
    }

    @Test
    fun afterDisconnectNothingMoreArrives() {
        bluetooth.ask("open", HC05)
        until { events.all.size == 1 }
        bluetooth.ask("close")
        SimulatedHc05.switchOff()
        Thread.sleep(50)
        until { true }
        assertEquals(listOf<Any?>("opened"), events.all)
    }
}
