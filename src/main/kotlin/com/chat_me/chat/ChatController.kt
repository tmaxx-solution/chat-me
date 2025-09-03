package com.chat_me.chat

import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController

@RestController
class ChatController(
    private val chatRepository: ChatRepository,
    private val chatWebSocketHandler: ChatWebSocketHandler
) {
    @GetMapping("/api/messages")
    fun recent(@RequestParam("limit", required = false) limit: Int?): List<ChatMessage> =
        chatRepository.recent(limit)

    @GetMapping("/api/users")
    fun users(): List<String> = chatWebSocketHandler.activeUsernames()

    @GetMapping("/api/private/history")
    fun privateHistory(
        @RequestParam("user") user: String,
        @RequestParam("peer") peer: String,
        @RequestParam("limit", required = false) limit: Int?
    ): List<ChatMessage> = chatRepository.privateBetween(user, peer, limit)
}