# QuickChat

QuickChat is a small macOS app that opens ChatGPT in a floating panel. Press Option+Space to show or hide the panel. Hiding it preserves the conversation and any unsent text. If it stays hidden for at least 10 minutes, opening it starts a new chat unless the composer has unsent text.

## How it works

- QuickChat renders `chatgpt.com` in its own `WKWebView`; it does not depend on a separate browser.
- Its WebKit data store keeps the sign-in session across app restarts. Sign in once inside QuickChat.
- The page remains loaded while the panel is hidden, so reopening it is quick.
- QuickChat keeps the composer in Chat mode and sets thinking effort to Instant. Its local web-view script intercepts the account effort-save request, so this choice does not update the account setting on other devices.
- Links outside ChatGPT and its sign-in pages open in the default browser.

## Requirements

- macOS 13 or later.
- Swift 5.9 or later and the Xcode command-line tools.
- Option+Space must be available. The ChatGPT desktop app may use the same shortcut.
- A ChatGPT account for sign-in.

## Build and run

```bash
git clone https://github.com/sskys18/quickchat.git
cd quickchat
swift test --scratch-path .build
./build.sh
open build/QuickChat.app
```

The build script creates `build/QuickChat.app` and signs it with an Apple Development identity configured in the script. If that identity is not available in your keychain, change the local `codesign` identity argument to one you control before building. Using a different signing identity can cause WebKit to request keychain access again.

The app adds a chat-bubble icon to the menu bar. Its menu provides Show or Hide, New Chat, and Quit. The first launch registers QuickChat as a login item. Manage it in System Settings under General, Login Items. Keep `build/QuickChat.app` at the same path while the login item is enabled.

## First use and controls

1. Launch the app and sign in from the QuickChat panel.
2. Press Option+Space, click outside the panel, or press Escape to hide it.
3. Use Option+Space or the menu bar item to reopen it. Choose New Chat from the menu to start a fresh conversation.
4. Choose Quit QuickChat from the menu to stop the app.

## Limitations

- Google sign-in may not work in an embedded web view. Email, phone, or Apple sign-in may work instead.
- ChatGPT may briefly show the account's saved thinking effort while the page loads, before QuickChat sets it to Instant.
- QuickChat depends on ChatGPT's website controls and behavior. A site change may affect the workflow.