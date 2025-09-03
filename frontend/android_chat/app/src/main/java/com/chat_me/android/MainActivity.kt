package com.chat_me.android

import android.os.Bundle
import android.widget.*
import androidx.appcompat.app.AppCompatActivity
import okhttp3.*
import okio.ByteString
import java.text.SimpleDateFormat
import java.util.*

class MainActivity : AppCompatActivity() {
    private lateinit var etUsername: EditText
    private lateinit var btnConnect: Button
    private lateinit var listMessages: ListView
    private lateinit var etMessage: EditText
    private lateinit var btnSend: Button

    private val client = OkHttpClient()
    private var webSocket: WebSocket? = null
    private val messages = mutableListOf<String>()
    private lateinit var adapter: ArrayAdapter<String>

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)

        etUsername = findViewById(R.id.etUsername)
        btnConnect = findViewById(R.id.btnConnect)
        listMessages = findViewById(R.id.listMessages)
        etMessage = findViewById(R.id.etMessage)
        btnSend = findViewById(R.id.btnSend)

        adapter = ArrayAdapter(this, android.R.layout.simple_list_item_1, messages)
        listMessages.adapter = adapter

        btnConnect.setOnClickListener {
            if (webSocket == null) connect() else disconnect()
        }
        btnSend.setOnClickListener { sendMessage() }
    }

    private fun connect() {
        val name = etUsername.text.toString().trim().ifEmpty { "Guest" }
        // Change host as needed: 10.0.2.2 for Android emulator, LAN IP for device
        val url = "ws://10.0.2.2:8080/ws/chat?username=" + java.net.URLEncoder.encode(name, "UTF-8")
        val request = Request.Builder().url(url).build()
        val listener = object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                runOnUiThread {
                    this@MainActivity.webSocket = webSocket
                    btnConnect.text = "Disconnect"
                    toast("Connected")
                }
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                // The backend sends JSON: {username, content, timestamp}
                // For simplicity just append raw content
                val entry = parseMessage(text)
                runOnUiThread {
                    messages.add(entry)
                    adapter.notifyDataSetChanged()
                    listMessages.smoothScrollToPosition(messages.size - 1)
                }
            }

            override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
                // ignore binary
            }

            override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                webSocket.close(1000, null)
                runOnUiThread { setDisconnected("Closing: $code $reason") }
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                runOnUiThread { setDisconnected("Error: ${t.message}") }
            }
        }
        client.newWebSocket(request, listener)
    }

    private fun parseMessage(json: String): String {
        // Very small ad-hoc parse to avoid a JSON dependency beyond OkHttp
        // Expect keys: "username", "content", "timestamp"
        fun findValue(key: String): String? {
            val pattern = "\"$key\"\s*:\s*\"".toRegex()
            val start = pattern.find(json)?.range?.last ?: return null
            val end = json.indexOf('"', start + 1)
            return if (end > start) json.substring(start + 1, end) else null
        }
        val user = findValue("username") ?: "?"
        val content = findValue("content") ?: json
        val tsNum = Regex("\"timestamp\"\s*:\s*(\\d+)").find(json)?.groupValues?.getOrNull(1)?.toLongOrNull()
        val time = tsNum?.let { SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(it)) } ?: ""
        return if (user == "SYSTEM") "$content  $time" else "$user: $content  $time"
    }

    private fun disconnect() {
        webSocket?.close(1000, null)
        setDisconnected("Disconnected")
    }

    private fun setDisconnected(msg: String) {
        webSocket = null
        btnConnect.text = "Connect"
        toast(msg)
    }

    private fun sendMessage() {
        val ws = webSocket ?: return
        val content = etMessage.text.toString().trim()
        if (content.isEmpty()) return
        val payload = "{" + "\"content\":\"" + content.replace("\"", "\\\"") + "\"}"
        ws.send(payload)
        etMessage.text.clear()
    }

    private fun toast(msg: String) = Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()
}
