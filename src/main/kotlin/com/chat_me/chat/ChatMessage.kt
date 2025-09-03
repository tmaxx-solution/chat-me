package com.chat_me.chat

import com.fasterxml.jackson.annotation.JsonIgnoreProperties

@JsonIgnoreProperties(ignoreUnknown = true)
data class ChatMessage(
    val username: String,
    val content: String,
    val timestamp: Long,
    val to: String? = null,
    val private: Boolean = false
)

@JsonIgnoreProperties(ignoreUnknown = true)
data class IncomingMessage(
    val content: String?,
    val to: String? = null
)