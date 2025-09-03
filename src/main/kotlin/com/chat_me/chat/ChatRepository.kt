package com.chat_me.chat

import org.springframework.stereotype.Component
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList

@Component
class ChatRepository {
    private val bufferSize = 100
    private val messages = CopyOnWriteArrayList<ChatMessage>()

    // Private conversations buffer per user pair key (sorted key: a|b)
    private val privateBufferSize = 200
    private val privateConversations: MutableMap<String, CopyOnWriteArrayList<ChatMessage>> = ConcurrentHashMap()

    fun add(message: ChatMessage) {
        messages.add(message)
        // Trim if exceeds buffer
        if (messages.size > bufferSize) {
            val toRemove = messages.size - bufferSize
            repeat(toRemove) { messages.removeAt(0) }
        }
    }

    fun recent(limit: Int? = null): List<ChatMessage> {
        val src = messages.toList()
        return if (limit == null || limit >= src.size) src else src.takeLast(limit)
    }

    fun addPrivate(from: String, to: String, message: ChatMessage) {
        val key = pairKey(from, to)
        val list = privateConversations.computeIfAbsent(key) { CopyOnWriteArrayList() }
        list.add(message)
        if (list.size > privateBufferSize) {
            val toRemove = list.size - privateBufferSize
            repeat(toRemove) { list.removeAt(0) }
        }
    }

    fun privateBetween(user1: String, user2: String, limit: Int? = null): List<ChatMessage> {
        val key = pairKey(user1, user2)
        val src = privateConversations[key]?.toList() ?: emptyList()
        return if (limit == null || limit >= src.size) src else src.takeLast(limit)
    }

    private fun pairKey(a: String, b: String): String {
        return if (a <= b) "$a|$b" else "$b|$a"
    }
}