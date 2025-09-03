package com.chat_me

import org.springframework.boot.autoconfigure.SpringBootApplication
import org.springframework.boot.runApplication

@SpringBootApplication
class ChatMeApplication

fun main(args: Array<String>) {
	runApplication<ChatMeApplication>(*args)
}
