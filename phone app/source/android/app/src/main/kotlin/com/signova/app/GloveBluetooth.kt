package com.signova.app

import android.Manifest.permission.BLUETOOTH_CONNECT
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager.PERMISSION_GRANTED
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID

/**
 * The connection to the HC-05 on the glove. The HC-05 uses classic Bluetooth and works
 * like a serial cable, so all we do is connect and hand every received byte to Dart.
 */
@SuppressLint("MissingPermission") // state() checks it before the app gets here
class GloveBluetooth(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private companion object {
        /** The standard number of the "serial port" service. Every HC-05 has it. */
        val SERIAL_PORT: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
        const val ASK_PERMISSION = 71
        const val ASK_TURN_ON = 72
    }

    private val main = Handler(Looper.getMainLooper())
    private var events: EventChannel.EventSink? = null
    private var connection: Connection? = null

    /** The Dart call that waits for the user's answer to an Android question. */
    private var question: MethodChannel.Result? = null

    private val adapter: BluetoothAdapter?
        get() = (activity.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager?)?.adapter

    init {
        MethodChannel(messenger, "signova/bluetooth").setMethodCallHandler(this)
        EventChannel(messenger, "signova/bluetooth/events").setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        events = sink
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "state" -> result.success(state())
            "askPermission" -> askPermission(result)
            "askTurnOn" -> askTurnOn(result)
            "openSettings" -> {
                openScreen(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                result.success(null)
            }
            "pairedDevices" -> result.success(pairedDevices())
            "open" -> {
                open(call.arguments as String)
                result.success(null)
            }
            "close" -> {
                close()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // ---- permission and switching on ----

    private fun mayConnect() = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
        activity.checkSelfPermission(BLUETOOTH_CONNECT) == PERMISSION_GRANTED

    private fun state(): String {
        val adapter = adapter ?: return "missing"
        return when {
            !mayConnect() -> "noPermission"
            !adapter.isEnabled -> "off"
            else -> "ready"
        }
    }

    private fun askPermission(result: MethodChannel.Result) {
        if (mayConnect()) return result.success(true)
        ask(result)
        activity.requestPermissions(arrayOf(BLUETOOTH_CONNECT), ASK_PERMISSION)
    }

    fun onPermissionAnswer(requestCode: Int, grantResults: IntArray) {
        if (requestCode != ASK_PERMISSION) return
        val allowed = grantResults.firstOrNull() == PERMISSION_GRANTED
        // After two refusals Android does not show the question again. Then only the settings help.
        if (!allowed && !activity.shouldShowRequestPermissionRationale(BLUETOOTH_CONNECT)) {
            val thisApp = Uri.fromParts("package", activity.packageName, null)
            openScreen(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, thisApp))
        }
        answer(allowed)
    }

    private fun askTurnOn(result: MethodChannel.Result) {
        ask(result)
        try {
            @Suppress("DEPRECATION") // the newer way needs an extra library
            activity.startActivityForResult(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE), ASK_TURN_ON)
        } catch (_: ActivityNotFoundException) {
            answer(false)
        } catch (_: SecurityException) {
            answer(false)
        }
    }

    fun onScreenClosed(requestCode: Int, resultCode: Int) {
        if (requestCode == ASK_TURN_ON) answer(resultCode == Activity.RESULT_OK)
    }

    private fun ask(result: MethodChannel.Result) {
        answer(false) // an older question is not on the screen any more
        question = result
    }

    private fun answer(yes: Boolean) {
        question?.success(yes)
        question = null
    }

    private fun openScreen(intent: Intent) {
        try {
            activity.startActivity(intent)
        } catch (_: ActivityNotFoundException) {
            // This phone does not have the screen.
        }
    }

    // ---- the connection ----

    private fun pairedDevices(): List<Map<String, Any>> {
        if (state() != "ready") return emptyList()
        return adapter!!.bondedDevices.map {
            mapOf(
                "name" to (it.name ?: it.address),
                "address" to it.address,
                "serial" to (it.uuids?.contains(ParcelUuid(SERIAL_PORT)) ?: false),
            )
        }
    }

    private fun open(address: String) {
        close()
        val adapter = adapter ?: throw IllegalStateException("no Bluetooth")
        connection = Connection(adapter.getRemoteDevice(address)).also { it.start() }
    }

    fun close() {
        connection?.end()
        connection = null
    }

    /** Connects, and then reads everything the glove sends until the connection ends. */
    private inner class Connection(private val glove: BluetoothDevice) : Thread("glove") {
        @Volatile private var socket: BluetoothSocket? = null
        @Volatile private var ended = false

        override fun run() {
            try {
                val input = connect().inputStream
                tell("opened")
                val buffer = ByteArray(512)
                while (!ended) {
                    val count = input.read(buffer) // waits here until something arrives
                    if (count < 0) break
                    tell(buffer.copyOf(count))
                }
            } catch (_: IOException) {
                // Switched off, out of range or not answering. Dart tries again later.
            } finally {
                end()
                tell("closed")
            }
        }

        /** Some phones and HC-05 copies refuse the normal way, so there are three. */
        private fun connect(): BluetoothSocket {
            val ways = listOf<() -> BluetoothSocket>(
                { glove.createRfcommSocketToServiceRecord(SERIAL_PORT) },
                { glove.createInsecureRfcommSocketToServiceRecord(SERIAL_PORT) },
                {
                    val onChannel = glove.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
                    onChannel.invoke(glove, 1) as BluetoothSocket
                },
            )
            for (way in ways) {
                if (ended) break
                try {
                    val opened = way()
                    socket = opened
                    opened.connect()
                    return opened
                } catch (_: Exception) {
                    closeSocket()
                }
            }
            throw IOException("the glove did not answer")
        }

        /** Also stops a connect() or read() that is still waiting. */
        fun end() {
            ended = true
            closeSocket()
        }

        private fun closeSocket() {
            try {
                socket?.close()
            } catch (_: IOException) {
                // It was already broken.
            }
        }

        /** Sends news to Dart, unless a newer connection has taken over. */
        private fun tell(news: Any) {
            main.post { if (connection === this) events?.success(news) }
        }
    }
}
