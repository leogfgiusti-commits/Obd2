package br.com.brito.painel_obd2

import android.annotation.SuppressLint
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Porta serial por Bluetooth clássico (SPP), que a maioria dos ELM327 baratos usa. Só fala com
 * aparelhos já pareados no Android. O outro lado do canal é `lib/obd/spp_link.dart`.
 * As permissões são pedidas pelo Dart antes; sem elas, a chamada volta como erro.
 */
@SuppressLint("MissingPermission")
class SppLink(private val context: Context, messenger: BinaryMessenger) {
    private companion object {
        val SPP: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")

        /** Pareados que nunca são um adaptador OBD. */
        val IGNORED = setOf(
            BluetoothClass.Device.Major.AUDIO_VIDEO,
            BluetoothClass.Device.Major.PHONE,
            BluetoothClass.Device.Major.COMPUTER,
            BluetoothClass.Device.Major.PERIPHERAL,
            BluetoothClass.Device.Major.WEARABLE,
        )
    }

    /** Uma conexão. Fechar o socket, de qualquer thread, solta quem estiver preso nele. */
    private class Session(val id: Int) {
        @Volatile var closed = false
        @Volatile var socket: BluetoothSocket? = null
        val writer = Executors.newSingleThreadExecutor()

        fun close() {
            closed = true
            try {
                socket?.close()
            } catch (_: IOException) {
            }
            writer.shutdown()
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "painel_obd2/spp")
    private var session: Session? = null

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                onCall(call, result)
            } catch (e: SecurityException) {
                result.error("permission", e.message, null)
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        session?.close()
        session = null
        main.removeCallbacksAndMessages(null)
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "bonded" -> result.success(bonded())
            "connect" -> connect(call.argument<Int>("id")!!, call.argument<String>("address")!!, result)
            "write" -> write(call.argument<Int>("id")!!, call.argument<ByteArray>("bytes")!!, result)
            "disconnect" -> {
                session?.takeIf { it.id == call.arguments }?.let {
                    it.close()
                    session = null
                }
                result.success(null)
            }
            "settings" -> {
                context.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun adapter() = context.getSystemService(BluetoothManager::class.java)?.adapter

    private fun bonded(): List<Map<String, String>> =
        adapter()?.bondedDevices.orEmpty()
            .filter { it.type != BluetoothDevice.DEVICE_TYPE_LE && it.bluetoothClass?.majorDeviceClass !in IGNORED }
            .map { mapOf("address" to it.address, "name" to (it.name ?: "")) }

    private fun connect(id: Int, address: String, result: MethodChannel.Result) {
        session?.close()
        val device = adapter()?.getRemoteDevice(address)
            ?: return result.error("unavailable", null, null)
        val s = Session(id)
        session = s
        Thread({
            val error = open(s, device)
            main.post {
                if (error == null) {
                    result.success(null)
                    Thread({ read(s) }, "spp-read").start()
                } else {
                    result.error("connect", error, null)
                }
            }
        }, "spp-connect").start()
    }

    /** Null se conectou, ou o motivo. Muitos clones só aceitam uma das três formas. */
    private fun open(s: Session, device: BluetoothDevice): String? {
        val ways = listOf<() -> BluetoothSocket>(
            { device.createRfcommSocketToServiceRecord(SPP) },
            { device.createInsecureRfcommSocketToServiceRecord(SPP) },
            // clones que não anunciam o serviço: direto no canal 1
            {
                device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
                    .invoke(device, 1) as BluetoothSocket
            },
        )
        var error = ""
        for (way in ways) {
            if (s.closed) return error
            try {
                val socket = way()
                s.socket = socket
                if (s.closed) {
                    socket.close()
                    return error
                }
                socket.connect()
                return null
            } catch (e: Exception) { // IOException, permissão ou reflexão
                error = e.message ?: e.javaClass.simpleName
                try {
                    s.socket?.close()
                } catch (_: IOException) {
                }
            }
        }
        return error
    }

    private fun read(s: Session) {
        val buf = ByteArray(1024)
        val why = try {
            val input = s.socket!!.inputStream
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                val bytes = buf.copyOf(n)
                main.post { if (session === s) channel.invokeMethod("data", mapOf("id" to s.id, "bytes" to bytes)) }
            }
            ""
        } catch (e: IOException) {
            e.message ?: ""
        }
        main.post {
            if (session !== s) return@post
            s.close()
            session = null
            channel.invokeMethod("closed", mapOf("id" to s.id, "reason" to why))
        }
    }

    private fun write(id: Int, bytes: ByteArray, result: MethodChannel.Result) {
        val s = session?.takeIf { it.id == id && !it.closed } ?: return result.error("closed", null, null)
        s.writer.execute {
            val error = try {
                s.socket!!.outputStream.write(bytes)
                null
            } catch (e: IOException) {
                e.message ?: ""
            }
            main.post { if (error == null) result.success(null) else result.error("write", error, null) }
        }
    }
}
