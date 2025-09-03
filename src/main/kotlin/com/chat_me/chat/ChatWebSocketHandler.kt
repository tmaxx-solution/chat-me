package com.chat_me.chat

import com.fasterxml.jackson.databind.ObjectMapper
import org.slf4j.LoggerFactory
import org.springframework.stereotype.Component
import org.springframework.web.socket.CloseStatus
import org.springframework.web.socket.TextMessage
import org.springframework.web.socket.WebSocketSession
import org.springframework.web.socket.handler.TextWebSocketHandler
import java.net.URLDecoder
import java.nio.charset.StandardCharsets
import java.util.concurrent.ConcurrentHashMap

@Component
class ChatWebSocketHandler(
    private val chatRepository: ChatRepository,
    private val objectMapper: ObjectMapper
) : TextWebSocketHandler() {

    private val log = LoggerFactory.getLogger(ChatWebSocketHandler::class.java)
    private val sessions: MutableMap<String, WebSocketSession> = ConcurrentHashMap()
    private val usernames: MutableMap<String, String> = ConcurrentHashMap()

    override fun afterConnectionEstablished(session: WebSocketSession) {
        sessions[session.id] = session
        val username = extractUsername(session) ?: "Guest-${session.id.take(6)}"
        usernames[session.id] = username
        // Send recent messages to the new client
        val recent = chatRepository.recent(50)
        recent.forEach { send(session, it) }
    }

    override fun handleTextMessage(session: WebSocketSession, message: TextMessage) {
        val username = usernames[session.id] ?: "Guest"
        val incoming = parseIncomingFull(message.payload) ?: return
        val content = incoming.content?.trim()
        if (content.isNullOrBlank()) return
        val now = System.currentTimeMillis()
        val toUser = incoming.to?.trim()?.takeIf { it.isNotEmpty() }
        if (toUser != null) {
            // Private message: deliver only to sender and recipient; also store in private history
            val pm = ChatMessage(username = username, content = content, timestamp = now, to = toUser, private = true)
            chatRepository.addPrivate(username, toUser, pm)
            sendPrivate(pm, session)
        } else {
            // Public message: store and broadcast
            val chatMessage = ChatMessage(username = username, content = content, timestamp = now)
            chatRepository.add(chatMessage)
            broadcast(chatMessage)
        }
    }

    override fun afterConnectionClosed(session: WebSocketSession, status: CloseStatus) {
        sessions.remove(session.id)
        val username = usernames.remove(session.id) ?: "Guest"
        val leaveMsg = ChatMessage(username = "SYSTEM", content = "$username left", timestamp = System.currentTimeMillis())
        chatRepository.add(leaveMsg)
        broadcast(leaveMsg)
    }

    fun activeUsernames(): List<String> = usernames.values
        .filter { it.isNotBlank() && it != "SYSTEM" }
        .distinct()
        .sorted()

    private fun broadcast(message: ChatMessage) {
        val json = objectMapper.writeValueAsString(message)
        val text = TextMessage(json)
        sessions.values.forEach { s ->
            if (s.isOpen) {
                try { s.sendMessage(text) } catch (e: Exception) { log.warn("Failed to send message", e) }
            }
        }
    }

    private fun send(session: WebSocketSession, message: ChatMessage) {
        try {
            val json = objectMapper.writeValueAsString(message)
            session.sendMessage(TextMessage(json))
        } catch (e: Exception) {
            log.warn("Failed to send message to session ${'$'}{session.id}", e)
        }
    }

    private fun sendPrivate(message: ChatMessage, senderSession: WebSocketSession) {
        val json = objectMapper.writeValueAsString(message)
        val text = TextMessage(json)
        // deliver to sender
        try {
            if (senderSession.isOpen) senderSession.sendMessage(text)
        } catch (e: Exception) {
            log.warn("Failed to send private message to sender", e)
        }
        // deliver to all sessions of recipient username
        val recipient = message.to
        if (recipient.isNullOrBlank()) return
        sessions.values.forEach { s ->
            if (s.id != senderSession.id && s.isOpen) {
                val u = usernames[s.id]
                if (u == recipient) {
                    try { s.sendMessage(text) } catch (e: Exception) { log.warn("Failed to send PM to recipient", e) }
                }
            }
        }
    }

    private fun parseIncomingFull(payload: String): IncomingMessage? {
        return try {
            if (payload.trim().startsWith("{")) {
                objectMapper.readValue(payload, IncomingMessage::class.java)
            } else {
                IncomingMessage(content = payload, to = null)
            }
        } catch (e: Exception) {
            log.warn("Failed to parse incoming payload: $payload", e)
            null
        }
    }

    private fun extractUsername(session: WebSocketSession): String? {
        val uri = session.uri ?: return null
        val query = uri.query ?: return null
        val params = query.split('&')
        for (p in params) {
            val parts = p.split('=')
            if (parts.size == 2 && parts[0] == "username") {
                return URLDecoder.decode(parts[1], StandardCharsets.UTF_8)
            }
        }
        return null
    }
}