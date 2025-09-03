# Flutter Chat-Me Client

This is a minimal Flutter chat client for the Chat-Me backend in this repository.

Features
- Connect via WebSocket to the backend
- Choose a username
- See join/leave system notifications and recent messages
- Send/receive messages in realtime
- Works on Android, iOS and Web (via web_socket_channel)

## Prerequisites
- Flutter SDK installed

## Project bootstrap
To avoid committing the full Flutter platform scaffolding, this folder contains only the app code and pubspec. Initialize the Flutter project and copy these files:

```bash
# From this directory (frontend/flutter_chat)
flutter create .
# Overwrite generated pubspec.yaml and lib/main.dart with the ones in this folder if prompted.
flutter pub get
```

## Run
Make sure the backend Spring Boot app is running locally on port 8080.

Then run on your desired platform:

```bash
# Web
dart run flutter_web_server # or simply
flutter run -d chrome

# Android (emulator or device)
flutter run -d android

# iOS (on macOS)
flutter run -d ios
```

The client connects to ws://localhost:8080/ws/chat by default. On Android, "localhost" is not your development machine:

Android specifics
- Android Emulator (AOSP/AVD): use ws://10.0.2.2:8080/ws/chat
- Genymotion Emulator: use ws://10.0.3.2:8080/ws/chat
- Physical device: use your computer's LAN IP, e.g. ws://192.168.1.50:8080/ws/chat, and ensure the firewall allows port 8080

To change the URL, edit `lib/main.dart` and adjust the base `ws://...` before running `flutter run`.

## Backend endpoints
- WebSocket: ws://<host>:8080/ws/chat?username=YOUR_NAME
- REST recent messages: GET http://<host>:8080/api/messages?limit=50
