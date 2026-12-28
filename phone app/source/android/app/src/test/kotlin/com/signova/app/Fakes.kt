package com.signova.app

import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import org.robolectric.Shadows.shadowOf

/** Takes the place of Flutter: the tests call the Kotlin classes directly. */
object NoFlutter : BinaryMessenger {
    override fun send(channel: String, message: ByteBuffer?) = Unit
    override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) = Unit
    override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) = Unit
}

/** Remembers everything that would have been sent to Dart. */
class Events : EventChannel.EventSink {
    val all = mutableListOf<Any?>()
    override fun success(event: Any?) { all += event }
    override fun error(code: String, message: String?, details: Any?) = throw AssertionError(message)
    override fun endOfStream() = Unit
}

class Answer : MethodChannel.Result {
    var answered = 0
    var value: Any? = null
    override fun success(result: Any?) { answered++; value = result }
    override fun error(code: String, message: String?, details: Any?) = throw AssertionError(message)
    override fun notImplemented() = throw AssertionError("not implemented")
}

fun MethodChannel.MethodCallHandler.ask(method: String, arguments: Any? = null) =
    Answer().also { onMethodCall(MethodCall(method, arguments), it) }

/** Runs what was posted to the main thread, until [done] or 5 seconds have passed. */
fun until(done: () -> Boolean) {
    val end = System.nanoTime() + 5_000_000_000
    while (!done()) {
        if (System.nanoTime() > end) throw AssertionError("waited too long")
        shadowOf(Looper.getMainLooper()).idle()
        Thread.sleep(2)
    }
}
