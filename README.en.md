<p align="center"><img src="design/logo.png" width="128" alt="Orboros logo: a metal snake biting its tail, with segments glowing in four colors"></p>

<p align="center"><sub><a href="README.md">Français</a> · <b>English</b></sub></p>

# Orboros

A Mac app to put together your own AI team and hand it a project. You send a message in a room: they discuss it, split the work, review each other and deliver the result.

**[Download Orboros](https://github.com/Andre27aj/Orboros/releases/latest/download/Orboros.zip)** (macOS 14 or later, Apple Silicon and Intel). The app's interface is in French; its button names are quoted as they appear.

![A room: the conversation on the left, one console strip per member on the right](design/capture-salon.png)

## Build your team

As many teams as you like, up to 8 members each. For each member you choose a name, a role, an AI, a model, a color, a symbol, and what they can do: write, create files, create or direct images, review, give an opinion. You also choose who leads.

In a room, click a member to change its AI or let it rest, or add an AI: this only affects that room.

![The Teams screen](design/capture-equipes.png)

| AI | What you need |
|---|---|
| **Claude** (Haiku, Sonnet, Opus, Fable) | [Claude Code](https://claude.com/claude-code), signed in to your account |
| **Gemini**, with Nano Banana images | Google Chrome signed in to [Gemini](https://gemini.google.com), the Claude extension for Chrome, and Claude Code |
| **Gemini** on the command line | the `gemini` tool, already signed in |
| **Mistral, Qwen, Llama, DeepSeek…** on your Mac | [Ollama](https://ollama.com) and the model you want, for example `ollama pull ministral-3:14b` |
| **OpenAI, Mistral, OpenRouter, DeepSeek, xAI, Groq, LM Studio…** | a key, pasted in the settings. Any OpenAI-compatible service works |

One of these is enough to get started.

## First launch

The app isn't signed with a paid Apple developer account, so macOS blocks it the first time:

1. open the `.zip`, drag **Orboros** to Applications and open it;
2. in **System Settings › Privacy & Security**, click **Open Anyway**.

After that, Orboros updates itself: every hour it checks GitHub for a new version, downloads it, verifies its signature and installs it when you quit, or right away with **Redémarrer** (Restart). macOS may then ask again for access to Chrome or to your keys.

If you use Gemini, macOS also asks whether Orboros can control Chrome. It needs this to close the Gemini pages it opened; pages opened before the prompt stay open.

## What you can do

### The team

- **AIs you already have:** the app finds Claude Code, Antigravity (`agy`), Codex and your Ollama models, and offers to add them to the team. Antigravity can also create images without Chrome. Antigravity and Codex have no access to your personal files or to the rest of the Mac.
- **Custom roles:** describe the person you need in one sentence, and the app writes the role and picks its AI. Keep it in **Mes rôles** (My roles) for your other teams.
- **Recruiting:** if a skill is missing, the leader suggests a recruit. You choose its AI, then accept or decline.
- **Local models:** the app suggests Ollama models suited to your Mac and installs them when you click, with the size shown first.
- **A single AI:** type `@Gemini` or `@Claude` to talk only to that one.
- **Memory:** your tastes and rules apply in every room. You can read, correct and delete them.

### The work

- **Existing project:** when you create a room, choose **Projet existant…** (Existing project). The team works on a copy of the folder, you review each difference, then apply what you want to keep. Old files are backed up and the last change can be undone in one click. Hidden files, keys recognized by name and installed packages aren't copied; the AIs on the team can read everything else. The team can't delete files. A deletion is never pre-selected, asks for confirmation and goes through the Trash.
- **Your files:** attach them with the paperclip or drag them into the conversation (PDF, Word, text, code, CSV, images; 20 per message, 50 MB each). They are copied to `recus/` and sent to the AIs on the team, including online services if you use any.
- **Preview:** click a file the team produced to see the page, code or document in the app.
- **Tests:** with your approval, the app can run the code it produced on an isolated copy, with no internet and no access to your other files. The team fixes it if it fails.
- **Session almost full:** at 90% (adjustable), another AI in the room or a model on your Mac takes over. Otherwise the team waits for the session to reset, and tells you.
- **Resuming:** after closing the app, stopping, or hitting a limit, **Reprendre** (Resume) picks up what wasn't finished. The Mac doesn't go to sleep on its own while work is running.
- **Small requests:** an image or a short text is done without debate or summary. You can turn this off in the settings.
- **Dictation:** the microphone next to **Envoyer** (Send) writes what you say. Nothing is sent until you click **Envoyer**.
- **Notifications:** when the team is done, replies to you or needs your approval.

### Images

- **Image series:** "10 icons, same style". The team first draws a model; once you approve it, it becomes the reference for the others (20 images at most), then a contact sheet compares them.
- **Transparent background:** ask for it in your message, or click **Fond transparent** under an image. The cutout runs on your Mac, uses no tokens, and the original is kept. A hole in the middle of the object (a handle, a ring) keeps the background color; **Vider les trous** (Clear holes) makes it transparent too.

### What you control

- **You stay in charge:** pause, an **Interrompre** (Interrupt) button, image approval, and a limit on calls per request.
- **Connections:** a member can consult GitHub, Google Drive, Notion or Google Calendar, without being able to change anything. GitHub uses your `gh` account; the others use your Claude account's connectors, so they need a Claude member.
- **Sending, with your approval:** a member can propose an issue, a comment or files on GitHub (always on a separate branch, with a pull request), or copy files to Google Drive (with the Google Drive app for Mac). You see exactly what will be sent, and nothing leaves without your click. Turn it on in the member's profile.
- **Leader's commands:** build, install, publish a version… Only the team leader can propose one. Each command is shown in full, with its risks, and waits for your approval (or **Tout accepter pour la session**, Accept everything for this session, which covers that room until you quit the app); it then runs for real, in your folder. You can turn this off in the settings.
- **Going back:** before each of the leader's commands, Orboros keeps a copy of the folder. You can return to it from the right-hand column. Anything already online doesn't change.
- **Clear limits:** the dashboard shows how much of your session and week you have used, for Claude and Antigravity, and when they reset.
- **Project folder:** the team only writes in the project folder, or in its copy, and runs no code apart from the tests and commands you accept.
- **Keys:** they live in your Mac's keychain and are only sent over https.

![The dashboard: one level meter per member, and tokens per day](design/capture-dashboard.png)

## Before you start

- **Cost:** online services bill every call. Driving Chrome goes through Claude and uses a lot of tokens (150,000 to 440,000 per exchange during testing, mostly cache).
- **Google's terms:** check that this automated use of Gemini complies with them.
- **Not tried for real yet:** 3D in Roblox Studio, online services with a key, and Gemini on the command line.

## For developers

- `scripts/build.sh` builds `dist/Orboros.app`; `scripts/build.sh public` builds the `.zip` to publish
- `swift test --disable-swift-testing`: engine tests with fake AIs
- `swift run essai projet|interrompre|equipe-dev|equipe-locale|image|gemini|local "text" [files…]`: a real run, outside your actual rooms
- `Orboros --clics <empty folder>`: presses the real buttons on sample data
- `Orboros --capture <data> <projects> <output>`: renders the screens as PNG

The workflow is in `Sources/OrborosCore/Moteur.swift`, the teams in `Equipes.swift`, and the AI calls in `Fournisseurs.swift`.

Data: `~/Library/Application Support/Orboros`. Projects: `~/Orboros`, which you can change in the settings.

AI logos belong to their owners. This project is not affiliated with any of them.

## License

© 2026 André Albuquerque Joaquim. Source visible, all rights reserved. The app is free to use.
