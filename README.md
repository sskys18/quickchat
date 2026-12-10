# QuickChat

Option+Space shows a small floating ChatGPT window. Press it again, press Escape, or click elsewhere to hide it. The conversation and any unsent text stay as they were. If the panel stayed hidden for 10 minutes or more, it opens on a new chat instead, unless unsent text is still in the composer.

## How it works

- QuickChat is a standalone app: it renders chatgpt.com in its own web view (WKWebView) inside a floating panel. It does not use or depend on any browser, so browser restarts or switching browsers do not affect it.
- The login lives in QuickChat's own web data store and survives restarts and reboots. Sign in once inside the panel. Google sign-in may refuse an embedded view; email, phone or Apple sign-in work.
- The page stays loaded while the panel is hidden, so opening is instant.
- QuickChat sets the cookie `codex_composer_mode=chat` in its own store so ChatGPT opens in Chat, and keeps thinking effort at Instant. The account-wide effort save is answered locally, so your other devices keep their setting.
- Links outside ChatGPT and its sign-in pages open in your default browser.

## Requirements

- macOS 13 or later.
- Option+Space must be free. The ChatGPT desktop app uses the same shortcut; quit it or change its shortcut.

## Build and run

    ./build.sh
    open build/QuickChat.app

`swift test --scratch-path .build` runs the tests.

A chat-bubble icon appears in the menu bar with Show or Hide, New Chat and Quit.

## Start at login

QuickChat registers itself as a login item the first time it runs. To stop that, turn it off under System Settings, General, Login Items. Keep `build/QuickChat.app` where it is; the login item points at that path.

## Known limits

- For a few seconds after ChatGPT loads, thinking effort can still show your account's setting before QuickChat puts it back to Instant.
