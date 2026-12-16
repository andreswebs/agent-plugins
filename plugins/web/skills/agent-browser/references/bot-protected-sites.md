# Bot-protected sites (Cloudflare, login walls)

Sites like Medium use Cloudflare Turnstile or similar challenges that detect
headless browsers. This page covers the tiered approach to handle them.

## Tier 1 — Light Cloudflare JS challenge

Some sites run a simple "Just a moment…" JS challenge that clears on its own
once the browser executes some JavaScript. Headed mode is usually enough:

```sh
AGENT_BROWSER_EXECUTABLE_PATH="/Applications/Chromium.app/Contents/MacOS/Chromium" \
agent-browser \
  --headed \
  --profile "${HOME}/Library/Application Support/Chromium/Default" \
  open "${URL}"

agent-browser wait --load networkidle
agent-browser get title
```

Watch the browser window. If the title is still "Just a moment…" after a few
seconds, you are hitting Tier 2.

## Tier 2 — Aggressive Turnstile (checkbox keeps looping)

Cloudflare Turnstile detects `navigator.webdriver` and other automation
signals. Even in headed mode with a real profile the checkbox challenge loops
endlessly. The fix is to hide automation signals via `--disable-blink-features=AutomationControlled`.

**Important:** `AGENT_BROWSER_ARGS` must be set **inline** in the same command as
`agent-browser open`. Each shell invocation is a new process, so a prior `export`
in a separate call will not be seen by the daemon at launch time.

```sh
AGENT_BROWSER_EXECUTABLE_PATH="/Applications/Chromium.app/Contents/MacOS/Chromium" \
AGENT_BROWSER_ARGS="--disable-blink-features=AutomationControlled" \
agent-browser \
  --headed \
  --profile "${HOME}/Library/Application Support/Chromium/Default" \
  open "${URL}"
```

Once the challenge clears, the browser is fully functional. If the challenge still
loops even with this flag, fall back to Tier 3.

**Medium specifically** uses this tier. After a one-time login through the headed
session, the session cookie is persisted in the Chromium profile — subsequent runs
do not require logging in again.

## Tier 3 — Manual login first (guaranteed to work)

For sites with the most aggressive bot protection, authenticate manually
**outside** agent-browser first. The session cookie is then persisted in the
Chromium profile and agent-browser can reuse it.

1. Close any agent-browser sessions: `agent-browser close --all`
2. Open Chromium normally (not through agent-browser) and navigate to the site.
3. Log in as usual.
4. Close Chromium.
5. Run agent-browser with the same profile — the authenticated session is
   already present in the profile:

```sh
AGENT_BROWSER_EXECUTABLE_PATH="/Applications/Chromium.app/Contents/MacOS/Chromium" \
AGENT_BROWSER_ARGS="--disable-blink-features=AutomationControlled" \
agent-browser \
  --headed \
  --profile "${HOME}/Library/Application Support/Chromium/Default" \
  open "${URL}"
```

You may still see a brief Cloudflare spinner, but it will clear because the
profile has a trusted, real-user session history.

## Setting defaults for ungoogled-chromium

Add to `~/.zshrc` / `~/.bashrc` so they are available in every interactive shell:

```sh
export AGENT_BROWSER_EXECUTABLE_PATH="/Applications/Chromium.app/Contents/MacOS/Chromium"
export AGENT_BROWSER_PROFILE="${HOME}/Library/Application Support/Chromium/Default"
```

With these in your shell profile, a simple `agent-browser --headed open "${URL}"`
uses ungoogled-chromium with your existing Chromium profile.

**Note on `AGENT_BROWSER_ARGS`:** This variable must be set in the same shell
invocation as `agent-browser open` (inline or via `export` in the same script),
not in a prior separate shell call. This matters when running commands via
Claude Code's Bash tool, where each tool call is a new process:

```sh
# Correct: set inline so the daemon sees it at launch
AGENT_BROWSER_ARGS="--disable-blink-features=AutomationControlled" \
agent-browser --headed open "${URL}"

# Wrong in multi-call contexts: the next Bash call won't see this export
export AGENT_BROWSER_ARGS="--disable-blink-features=AutomationControlled"
# (separate tool call)
agent-browser --headed open "${URL}"   # ← AGENT_BROWSER_ARGS is empty here
```

## Browser paths by platform

| Platform                                  | Path                                                                           |
| ----------------------------------------- | ------------------------------------------------------------------------------ |
| macOS (ungoogled-chromium / Chromium.app) | `/Applications/Chromium.app/Contents/MacOS/Chromium`                           |
| macOS (Google Chrome)                     | `/Applications/Google Chrome.app/Contents/MacOS/Google Chrome`                 |
| macOS (Brave)                             | `/Applications/Brave Browser.app/Contents/MacOS/Brave Browser`                 |
| Linux                                     | `/usr/bin/chromium` or `/usr/bin/chromium-browser` or `/usr/bin/brave-browser` |

## Profile paths by platform

| Platform                                  | Default Chromium profile                                    |
| ----------------------------------------- | ----------------------------------------------------------- |
| macOS (ungoogled-chromium / Chromium.app) | `${HOME}/Library/Application Support/Chromium/Default`      |
| macOS (Google Chrome)                     | `${HOME}/Library/Application Support/Google/Chrome/Default` |
| Linux                                     | `${HOME}/.config/chromium/Default`                          |

Pass the **full path** to `--profile` (not just the profile name) when using a
non-default user data directory. The profile name shorthand (e.g. `Default`)
only works with Google Chrome's default data directory.

## When `--headed` is required

Always use `--headed` when:

- The site shows "Just a moment…" or a Cloudflare challenge in headless mode.
- You need to solve a CAPTCHA or click through a Turnstile checkbox.
- You are authenticating to a site for the first time from a profile.
- The site requires interaction (OAuth popup, email magic link, etc.).

For sites you have already authenticated in the profile, headless mode usually
works after the initial Tier 3 setup.
