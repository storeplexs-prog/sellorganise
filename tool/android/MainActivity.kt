// The package line is added by tool/prepare.sh.
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/** Prints on a printer plugged into the phone with a USB (OTG) cable. */
class MainActivity : FlutterFragmentActivity() {
    private val action = "com.sellorganise.USB_PERMISSION"

    private val usb: UsbManager
        get() = getSystemService(Context.USB_SERVICE) as UsbManager

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sellorganise/usb")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "printers" -> result.success(printers())
                        "devices" -> result.success(devices())
                        "permission" -> permission(call.argument<String>("id")!!, result)
                        "info" -> result.success(info(call.argument<String>("id")!!))
                        "send" -> send(
                            call.argument<String>("id")!!,
                            call.argument<ByteArray>("data")!!,
                            result
                        )
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("usb", e.message ?: e.toString(), null)
                }
            }
    }

    /** The interface that takes print data, and its outgoing end. */
    private fun port(d: UsbDevice): Pair<UsbInterface, UsbEndpoint>? {
        var other: Pair<UsbInterface, UsbEndpoint>? = null
        for (i in 0 until d.interfaceCount) {
            val face = d.getInterface(i)
            val printer = face.interfaceClass == UsbConstants.USB_CLASS_PRINTER
            // Some label printers call themselves something else, so take any
            // device that accepts data, except pen drives and keyboards.
            if (face.interfaceClass == UsbConstants.USB_CLASS_MASS_STORAGE ||
                face.interfaceClass == UsbConstants.USB_CLASS_HID ||
                face.interfaceClass == UsbConstants.USB_CLASS_AUDIO
            ) continue
            for (e in 0 until face.endpointCount) {
                val end = face.getEndpoint(e)
                if (end.type == UsbConstants.USB_ENDPOINT_XFER_BULK &&
                    end.direction == UsbConstants.USB_DIR_OUT
                ) {
                    if (printer) return Pair(face, end)
                    if (other == null) other = Pair(face, end)
                }
            }
        }
        return other
    }

    private fun device(id: String): UsbDevice =
        usb.deviceList[id] ?: throw Exception("The printer was unplugged.")

    private fun printers(): List<Map<String, Any>> =
        usb.deviceList.values.filter { port(it) != null }.map {
            mapOf(
                "id" to it.deviceName,
                "name" to (it.productName ?: it.manufacturerName ?: "USB printer"),
                "vendor" to it.vendorId,
                "product" to it.productId
            )
        }

    /** Everything on the cable, to see why a printer is not picked up. */
    private fun devices(): List<String> =
        usb.deviceList.values.map { d ->
            val kinds = (0 until d.interfaceCount).map { d.getInterface(it).interfaceClass }
            "${d.productName ?: d.manufacturerName ?: "USB device"} " +
                "(id ${d.vendorId}:${d.productId}, type ${kinds.joinToString()})"
        }

    /** What the printer says about itself, with its command languages. */
    private fun info(id: String): String {
        val d = device(id)
        val (face, _) = port(d) ?: return ""
        val link = usb.openDevice(d) ?: return ""
        try {
            link.claimInterface(face, true)
            val buf = ByteArray(1024)
            val n = link.controlTransfer(0xA1, 0, 0, face.id shl 8, buf, buf.size, 1000)
            return if (n > 2) String(buf, 2, n - 2, Charsets.ISO_8859_1) else ""
        } finally {
            link.releaseInterface(face)
            link.close()
        }
    }

    private fun permission(id: String, result: MethodChannel.Result) {
        val d = device(id)
        if (usb.hasPermission(d)) {
            result.success(true)
            return
        }
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                unregisterReceiver(this)
                result.success(usb.hasPermission(d))
            }
        }
        val filter = IntentFilter(action)
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receiver, filter)
        }
        val flags = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
        val ask = Intent(action).setPackage(packageName)
        usb.requestPermission(d, PendingIntent.getBroadcast(this, 0, ask, flags))
    }

    private fun send(id: String, data: ByteArray, result: MethodChannel.Result) {
        val d = device(id)
        val (face, end) = port(d) ?: throw Exception("This is not a printer.")
        val link = usb.openDevice(d) ?: throw Exception("The printer could not be opened.")
        thread {
            var error: String? = null
            try {
                if (!link.claimInterface(face, true)) throw Exception("Another app is using the printer.")
                var at = 0
                while (at < data.size) {
                    val size = minOf(8192, data.size - at)
                    val sent = link.bulkTransfer(end, data, at, size, 15000)
                    if (sent <= 0) throw Exception("The printer stopped taking data. Check paper and cable.")
                    at += sent
                }
                link.releaseInterface(face)
            } catch (e: Exception) {
                error = e.message ?: e.toString()
            } finally {
                link.close()
            }
            runOnUiThread {
                if (error == null) result.success(true) else result.error("usb", error, null)
            }
        }
    }
}
