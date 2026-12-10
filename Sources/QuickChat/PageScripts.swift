// JavaScript that runs inside QuickChat's own ChatGPT web view. Scripts never read a cookie.

/// What the web view is showing.
enum PageState: String {
    case loading
    case signIn = "signin"
    case ready

    /// Anything unexpected counts as still loading, so QuickChat keeps waiting instead of acting on a broken page.
    init(reported: Any?) {
        self = (reported as? String).flatMap(PageState.init(rawValue:)) ?? .loading
    }
}

enum PageScripts {
    /// Path of the request ChatGPT sends to save the thinking effort to the account.
    static let accountSavePath = "/backend-api/settings/user_last_used_model_config"

    /// Installed at document start. Answers the account effort save locally, so choosing Instant here does not
    /// change the owner's setting on other devices. Every other request goes to the server unchanged.
    static let keepEffortLocal = #"""
    (() => {
      const original = window.fetch;
      window.fetch = function (input, init) {
        try {
          const url = new URL(input instanceof Request ? input.url : String(input), location.href);
          const method = (init?.method ?? (input instanceof Request ? input.method : 'GET')).toUpperCase();
          if (method === 'PATCH' && url.origin === 'https://chatgpt.com' && url.pathname === '\#(accountSavePath)') {
            return Promise.resolve(new Response('{}', { status: 200, headers: { 'content-type': 'application/json' } }));
          }
        } catch (_) {}
        return original.apply(this, arguments);
      };
    })();
    """#

    /// Function body for `callAsyncJavaScript`. Installs the page helpers once per load and returns
    /// `loading`, `signin` or `ready`. `ready` means the composer exists and thinking effort is Instant.
    static let prepare = #"""
    if (location.host !== 'chatgpt.com') return /(^|\.)openai\.com$/.test(location.host) ? 'signin' : 'loading';
    if (!window.__quickchat) {
      const q = (window.__quickchat = {});
      q.composer = () => document.querySelector('div.ProseMirror[contenteditable="true"]');
      // A hidden web view slows setTimeout. MessageChannel is not slowed.
      const tick = () => new Promise(r => { const c = new MessageChannel(); c.port1.onmessage = () => r(); c.port2.postMessage(0); });
      q.until = async (test, maxMs) => {
        const end = performance.now() + maxMs;
        while (!test() && performance.now() < end) await tick();
        return test();
      };
      const effortButton = () => [...document.querySelectorAll('button[aria-label="Select ChatGPT model"]')].find(b => b.getBoundingClientRect().width > 0);
      const isInstant = () => /Instant/.test(effortButton()?.innerText ?? '');
      const setInstant = async () => {
        for (let attempt = 0; attempt < 3 && !isInstant(); attempt++) {
          const button = effortButton();
          if (!button) { await q.until(effortButton, 300); continue; }
          for (const type of ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click']) {
            button.dispatchEvent(new (type.startsWith('pointer') ? PointerEvent : MouseEvent)(type, { bubbles: true, cancelable: true, button: 0, pointerType: 'mouse' }));
          }
          const slider = () => document.querySelector('[role="menu"] [aria-label="Power"]');
          const step = () => document.querySelector('[role="menu"] [role="status"]')?.innerText ?? '';
          const opened = await q.until(slider, 1500);
          for (let i = 0; opened && i < 5 && !/^Instant/.test(step()); i++) {
            const before = step();
            slider().focus();
            slider().dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowLeft', code: 'ArrowLeft', keyCode: 37, bubbles: true, cancelable: true }));
            await q.until(() => step() !== before, 500);
          }
          document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', code: 'Escape', keyCode: 27, bubbles: true, cancelable: true }));
          await q.until(() => !document.querySelector('[role="menu"]'), 500);
          await q.until(isInstant, 300);
        }
        return isInstant();
      };
      let running = null;
      q.ensureInstant = () => (running ??= setInstant().finally(() => { running = null; }));
      // ChatGPT replaces the effort with the account's saved one shortly after load, so keep putting it back.
      setInterval(async () => {
        if (running || !effortButton() || isInstant()) return;
        const box = q.composer();
        const hadFocus = !!box && document.activeElement === box;
        await q.ensureInstant();
        if (hadFocus) box.focus();
      }, 250);
    }
    const q = window.__quickchat;
    if ([...document.querySelectorAll('button, a')].some(e => /^(log in|sign up)/i.test((e.innerText || '').trim()))) return 'signin';
    if (!q.composer()) return 'loading';
    return (await q.ensureInstant()) ? 'ready' : 'loading';
    """#

    /// Function body for `callAsyncJavaScript`. Puts the cursor in the composer if the page has one.
    static let focusComposer = #"""
    document.querySelector('div.ProseMirror[contenteditable="true"]')?.focus();
    return true;
    """#

    /// Function body for `callAsyncJavaScript`. Presses ChatGPT's own New chat control and focuses the composer.
    static let composerHasText = #"""
    const composer = document.querySelector('div.ProseMirror[contenteditable="true"]');
    return !!composer && composer.innerText.trim() !== '';
    """#

    static let newChat = #"""
    const controls = [...document.querySelectorAll('button, a')].filter(e => (e.getAttribute('aria-label') || e.innerText || '').trim() === 'New chat');
    const control = controls.find(e => e.getBoundingClientRect().width > 0) ?? controls[0];
    if (!control) throw new Error('ChatGPT has no New chat control on this page');
    control.click();
    const composer = () => document.querySelector('div.ProseMirror[contenteditable="true"]');
    const end = performance.now() + 3000;
    while (!composer() && performance.now() < end) await new Promise(r => setTimeout(r, 50));
    composer()?.focus();
    return true;
    """#
}
