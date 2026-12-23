---
name: settings-check
description: Open each Sysbar settings page in a beta build and check its content with code.
---
<!-- ste-lint -->

# Settings check (Sysbar)

Use this job skill when a change touches the settings window or a settings page.
It runs on the MacBook. It needs `cua-driver` and an Apple Development identity.

Code decides the result. No model is used.

`scripts/ship.sh --publish` builds the beta and does the `pages` check before each release.

Limits and traps:

- The installed Sysbar and the beta do not run together. The check quits the installed app and starts it again.
- Settings windows open on the screen. Tell the owner before you start.
- The check reads the English texts. It starts the beta with English.
- A text change in a page makes the check fail. Then run `check.py capture` and update `pages.json`.
- A new page needs a new line in `pages.json`. The check does not find a new page itself.
- The check reads texts only. It does not press a control and it does not test an action.

Do the steps in order. Record each step with `hq job-skill step settings-check STEP`.

- [ ] `build` — Build the beta app.
  `DEV_SIGN_IDENTITY=HASH scripts/bundle.sh`

- [ ] `tests` — Test the checker and its use in `scripts/ship.sh`.

- [ ] `pages` — Check each settings page.

- [ ] `fault` — Prove that a wrong page fails.

Finish the job:

```sh
hq job-skill finish settings-check --repo .
```
