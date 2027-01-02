<p align="center"><img width="82" alt="Glance" src="site/glance.svg"></p>
<h1 align="center">Glance</h1>

<p align="center">Live captions in 94 languages, translated into your language.<br>For Mac audio, your microphone or both. Captions and translation run on device.</p>

<p align="center"><a href="https://github.com/nirtamir2/glance/releases/latest/download/Glance.dmg">Download for Mac</a> · <a href="https://glance.nirtamir.com/#preview">Play the demo</a> · <a href="#build-from-source">Build from source</a> · <a href="https://github.com/nirtamir2/glance/issues">Report an issue</a></p>

![Follow every conversation. Live captions in 94 languages, translated into your language. A MacBook shows the Glance demo, with a Spanish question and its English translation under the notch.](site/social.png)

Glance runs in the menu bar on Apple silicon Macs with macOS 15 or later. Glance downloads language packs as you choose them. Once downloaded, captions and translation run offline. No account or API key is required.

## Quick start

1. Download [**Glance.dmg**](https://github.com/nirtamir2/glance/releases/latest/download/Glance.dmg), open it and drag Glance to Applications. Or install with Homebrew: `brew install --cask nirtamir2/tap/glance`. Releases from 0.8.5 are signed with Developer ID and notarized by Apple. A zip is also on the [latest release](https://github.com/nirtamir2/glance/releases/latest) page. You can also build from source below.
2. On first launch, a short tour asks which languages you hear and whether to listen to both sides of a call, then lets you try live captions with a spoken sentence. The button shows the download size before anything is fetched. Close the window to set up later. To see the tour again, quit Glance and run `open -a Glance --args --welcome`.
3. Click the captions bubble in the menu bar. It fills in while Glance listens. In the row below **Start captions**, choose **System + mic** for both sides of a call, **System audio** for apps and calls only, or **Microphone** for your voice. Glance starts with both and remembers your choice. Stop captions before switching. With both, the live caption follows the other side and the transcript names each turn **Them** or **Me**. See [Both sides of a call](#both-sides-of-a-call).
   **Languages**, **Translation**, **Placement**, **Transcripts** and **Shortcuts** open from the list below it. Translation is off until you turn it on. Under **Placement**, choose **Preview** to try a layout without capturing audio.
4. Press **⌥⌘G** or choose **Start captions**. Allow access to your selected sources when macOS asks.
5. Scroll up over the **Notch** to read an earlier phrase while Glance keeps listening. Scroll down to step forward or click **Live** to catch up. In any layout, tap **⌥⌘B** or choose **Pause reading**, then use the menu arrows to step through phrases. Tap **⌥⌘B** again to return to live captions. Hold the shortcut for a quick pause and release to resume.
6. Press **⌥⌘G** again to stop. The full transcript stays available. If you paused scrolling, choose **Show latest** to see the remaining lines. Copy or save the transcript as UTF-8 text before starting the next session, or turn on [Save to files](#save-to-files) to keep each conversation automatically. Choose **Clear**, then **Clear?** to remove it from memory. Quit with the power button.

If you see no captions, check **Screen & System Audio Recording** or **Microphone** in System Settings → Privacy & Security for your chosen input, then restart Glance. Some protected content may be unavailable. If the shortcut is taken, use the menu bar control.

Use the [**Microphone** menu](docs/microphone.png) below the audio sources to pick an input for captions and dictation. **System default** follows your Mac when you connect or disconnect headphones. Pick a specific mic to keep using it with different headphones. This leaves the Mac’s sound settings alone. If the chosen mic is unavailable, Glance won’t switch to a different one. With **System + mic**, Mac audio continues. Reconnect the mic or choose another, then start again.

### Both sides of a call

With **System + mic**, Glance listens to your Mac’s audio and your microphone separately, so a sentence isn’t lost when you both talk at once.

- The live caption shows only the other side. Your completed words go to the transcript, its copies and saved files, and suggested replies.
- In the transcript window your words are green and the other side’s are white. Copies and saved files name each turn **Them** or **Me**, since plain text has no color.
- **Them** is everything your Mac plays, even when several people are on the call. **Me** is everything your microphone hears, including other people in the room.
- With several languages, Glance picks the language for each side on its own.
- Without a microphone, or if you don’t allow access to it, Glance still captions the other side and says so in the menu.
- Headphones work best. Bluetooth headphones can sound worse while their microphone is on. Choose **System audio**, or your built-in microphone in Glance, to avoid that. Without headphones your microphone also hears the call. Glance recognizes that echo and leaves it out, but it needs a few seconds of sound to do so. The other side’s first sentence can appear as yours too, and your words can be lost if you talk over loud speakers.

### Save to files

Open **Transcripts** in the menu bar and turn on **Save to files** to keep a Markdown file for each conversation. It is off by default. Files go to `Documents/Glance` unless you click the folder name and choose **Choose Folder…**. An Obsidian vault works well. macOS may ask for access to the folder.

- Each file is named after its start time, such as `2027-01-01 14.05.md`. A new file begins when you start captions, or when someone speaks after more than ten minutes of silence.
- Each completed caption is added as you go, with its translation and a time for every new minute. Conversations recorded with **System + mic** name each turn. Drafts are never saved. A caption can wait up to 20 seconds for its translation.
- Glance only adds to the end of a file, so you can type notes in it during a call.
- Turning this on during a session includes the captions already in it. Anything said after you turn it off stays out of the file, even if you turn it on again.
- If a file can’t be written, the menu shows **Couldn’t save**. Captions continue and Glance keeps trying. When you stop, you can use **Save…** to keep a copy.

Only text is saved, never audio. Files stay until you delete them. **Clear** does not remove them. If iCloud or another service syncs the folder, it uploads the transcripts too. Let people know when you keep a transcript.

### Updates

Starting with 0.9, downloaded copies check GitHub for signed updates automatically. Open the circular arrows in the Glance panel to check now, change automatic checks or enable **Install Updates on Quit**. Save any transcript you need before quitting. If you have an older version, replace it once using the DMG. Local source builds do not check for updates.

### Speech vocabulary

Open **Languages** in the menu bar, then **Vocabulary**. Add up to 32 names or terms, one per line (64 characters each), and choose **Save**. Clear the list and save to remove it. Spelling hints take effect on the next caption session. They can influence similar words and do not guarantee exact spelling.

Reblood and Glance share this plain-text list at `~/Library/Application Support/Speech Vocabulary/terms.txt` on this Mac. Pairly can read it when you opt in. The list is never populated from audio or screen history.

For a recurring mistake, add a line such as `Versal = Vercel` under **Corrections in Glance**. Glance replaces matching whole words or phrases in captions before translation. Matching ignores case and prefers the longest match. Corrections apply to all spoken languages starting with the next session. You can save up to 32 rules with 64 characters per side. These rules stay in Glance’s local preferences, separate from the shared list.

### Language packs

Open **Languages** in the menu bar and pick every language you hear, in any combination. Glance offers 94 TinyASR choices including dialects and script variants. Your choices come first, followed by other languages marked **Ready** that you can use offline. Type a few letters to find one by its English or native name and press Return to pick it. Two variants of the same language, such as European and Brazilian Portuguese, replace each other because they sound too alike to tell apart.

With more than one language, Glance detects which one is spoken after pauses. When it is uncertain, it listens for up to half a second longer before switching. A close call keeps the previous language. Pick only the languages you expect: each one adds 50 to 60 MB of memory while listening, and a longer list makes the first words after a switch easier to mistake for a similar language.

If recognition stalls, Glance checks two short stretches of audio on this Mac. If both point to another language you picked, Glance can switch even without a pause. With a single language, Glance skips that speech and checks once a second for your language to return. A few draft words may appear before Glance catches a mismatch.

**Download** in either page fetches what is missing and shows the size first. To translate, open **Translation**, turn it on and choose a target language. Stop listening before changing the languages. Glance remembers the translation setting for each set of languages.

Some languages share a download. Spanish, Italian and Portuguese use the same speech pack. You can translate into 240+ languages. The exact list depends on the spoken language. Glance prefers direct models, and shows **Via English** when translation takes two steps. Translation quality varies, especially for low-resource languages, names, numbers and dates.

The first download contacts Hugging Face for the selected model files. Audio stays on your Mac. Captions and translation work offline. Only the optional Copilot feature sends caption text to a model when you ask. You can cancel or retry a download in the menu. Completed packs stay in `~/Library/Application Support/Glance/Models`. While stopped, open **Languages**, then **Manage downloads** to see storage used on your Mac or remove a pack with a second click. Speech files expand after download, so their size on disk may be larger. Removing a shared pack affects every language that uses it.

### Reading live captions

To launch Glance and start captions in one step, run `open ~/Applications/Glance.app --args --listen` while Glance is closed. A normal launch leaves listening off.

Glance splits speech at punctuation, pauses and word boundaries. The panel reserves two lines per language. Words appear as you speak. The last word of a draft can wait up to 380 ms for confirmation. Once two words are visible, Glance can start translating a draft without waiting for the next speech update. It checks more translation options for each completed phrase and saves only that result in the transcript.

After the first preview, Glance groups new words to reduce translation rewrites. Each completed translation stays on screen for at least 800 ms before the next phrase takes its place. Both lines switch together. If speech runs ahead, Glance goes straight to the latest ready phrase. Once the reading time is up, a phrase that has waited a second can appear even if its translation is pending. Scroll back to see skipped phrases. All finalized phrases remain in the transcript.

Each trackpad gesture or wheel tick moves one phrase. The time on the left shows how long ago Glance recognized the phrase. Keep the pointer over the notch to keep reading. After two seconds outside the notch, Glance returns to the latest words if speech continued, or returns to the listening strip if the room is quiet. Moving the pointer back cancels the countdown. **Pause reading** and **⌥⌘B** let you stay paused even with the pointer elsewhere. Click **Live** to catch up immediately.

New words brighten over 120 ms. Corrections stay at full contrast. Enable **Reduce Motion** in macOS Accessibility settings to skip the notch movement and show each new word at full contrast.

To read at your own pace, open **Transcript** and scroll up or choose **Pause scrolling**. Glance counts new captions as you read. Only completed captions and their translations go into the transcript.

### Placement

- **Notch** shows sound bars and the languages beside the camera while listening. The first words expand it into one piece, 440 points wide, with the audio source and the controls beside the camera. After six seconds of silence it folds back to the listening strip. Stop captions to hide it. Hold **⌥ Option** to pass clicks and scrolling through to the app underneath. Hold it over the top edge to reveal menu items behind the notch. On a display without a camera cutout it hangs below the menu bar.
- Pull the captions down to tear them off the notch, then drop them anywhere on any display. Drop them near the top center of a display to dock them there. An outline shows the spot. Glance remembers the display.
- **Top** and **Bottom** put a click-through panel on the selected screen.
- **Floating** captions stay where you drop them. Drag them by their background. Point at them for the controls. Click the arrow in the corner or double-click the captions to send them back to the top of that display.
- Choosing **Notch** or **Floating** in the menu brings the captions to the display with that menu.

### Translate a selection and dictate

For [English captions translated into Hebrew and a reply typed in English](docs/live-reply.gif), select English and Hebrew in **Languages**, Hebrew in **Translation** and English in [**Shortcuts → Dictation**](docs/dictation.png). Download any missing packs. Put the cursor in the chat field.

- Hold **⌃⌥D** to dictate in the language you speak.
- Hold **⌃⌥⇧D** to dictate and paste a translation. Glance leaves phrases already in the output language unchanged.
- Press **⌃⌥V** to paste the last completed dictation again. This uses the exact output from History, even in a different app. Clearing History or reaching the entry limit removes it.
- Press **⌃⌥T** to replace selected text with a translation into the language set under **Translation**. Glance detects the language of the selection and uses one of your spoken languages when a short text is unclear. Select up to 5,000 characters. This shortcut also works during captions if the required models are available.

While you dictate, Mac audio continues to feed live captions. Glance diverts the microphone to your message, so those mic samples stay out of the transcript, automatic saves and suggested replies. Microphone-only captions resume when you finish. **Your call app can still hear you.** Mute there if you want a private reply. Headphones help keep the other side out of your message.

Under **Shortcuts → Dictation**, select **All apps** to set the default output for **⌃⌥⇧D**. Select an open app and choose a language to override it. For example, write in English in Slack and Hebrew in Messages. Choose **Use default** to remove that rule. Turn off **Dictation shortcuts** to free all three dictation keys. Selection translation remains available.

In **Labs**, **Read translations aloud** uses installed macOS voices for newly pasted translations when captions are off. It starts off disabled. Press **Esc** to stop playback.

Wait for **Listening**, then speak. The bars respond to sound unless Reduce Motion is on. If there’s no mic signal after two seconds, check the input and mute switch. A separate panel previews your current phrase and its translation while captions are on. With captions off, the preview appears at the notch. Release the keys to paste the full result once. Glance listens for another 150 ms to catch the last syllable. To keep dictating without holding the keys, tap either dictation shortcut to start and tap it again to finish. **Esc** cancels before pasting. If Glance detects a different app, field or cursor position, or can’t verify focus, it copies the result for you to paste with **⌘V**. Some apps don’t report the cursor position. Keep the cursor in place until pasting finishes. It never presses Send.

[Watch Hebrew dictation become an English message](docs/translated-dictation.gif) in a test field with synthesized speech.

Drafts can change. Check names, dates and numbers before sending. **Transcripts → History** keeps the original alongside the final translation. If translation fails, Glance leaves the original there and pastes nothing.

macOS asks for **Accessibility** the first time you use a shortcut to copy or paste. Dictation also needs the **Microphone**. Glance temporarily borrows the clipboard for insertion and restores it unless you copied something else. Results are plain text, so formatting in the selection is lost.

Open [**Shortcuts**](docs/shortcuts.png) in the menu bar to check permissions and models, change the keys, remove a shortcut or restore the defaults. VoiceOver uses ⌃⌥ for its own commands, so choose other keys if you use it.

**History**, under **Transcripts**, lists up to 200 recent translations, dictated texts and translated captions. It stays in memory until you choose **Clear** there or quit. Clearing the transcript also removes its captions from History.

### Suggested replies

Open **Copilot** in the menu bar, turn on **Suggest replies**, choose a provider and model, then click **Save**. Use **Preview** to try a sample question without capturing audio.

Click the reply arrow in **Notch** or **Floating**, or press **⌥⌘A** in any layout. You can use the shortcut before anyone speaks. **Live replies** shows which provider is active. Click **Stop** or press **⌥⌘A** again to end suggestions while captions continue.

Glance suggests one short sentence after a pause. New words clear the old suggestion right away. With **System + mic**, Glance also clears it and cancels any pending request when it recognizes your answer. With **Microphone** alone, Glance can’t tell who is speaking. The model can skip a turn when there’s nothing to say.

Click the mint sentence to copy it. When translation is on, Glance translates the reply with your local language pack. Click the translation to copy it separately. Glance never speaks a suggestion, sends it as a message or adds it to your transcript.

Looking back hides suggestions until you return to **Live**. After six seconds of silence, the overlay collapses while replies stay on. In the quiet notch, click the provider name to stop replies. Stopping captions or switching providers ends live replies. After two consecutive provider errors, Glance pauses requests until you stop and restart replies.

Copilot is off by default. Glance uses your existing **Codex**, **Claude Code**, **Cursor** or **OpenCode** CLI sign-in. You can also choose a local chat model installed in **Ollama**. Glance reads model lists from the providers and available T3 Code caches. Credentials stay with each CLI.

Search by name or enter a CLI model ID. OpenCode uses `provider/model`. Star a model to add it to **Favorites**. While the picker is open, use **⌘1** through **⌘9** to select a favorite, then click **Save**. Choose a reasoning level where supported. Codex **Fast mode** is optional and may cost more.

While captions or a preview are active, Glance prepares the selected provider without sending any conversation text. While replies are on, each request shares your optional instructions and the conversation: up to four phrases before you started and everything since, limited to the last 300 phrases. Nothing is shared before you start or after you stop. Cloud providers can retain this text and apply usage limits or charges. Glance never sends audio to a model. It remembers your provider and model, and discards instructions on quit. Replies can be inaccurate or visible while sharing your screen. Check them before speaking.

### Privacy and limitations

Glance launches with listening off. The first time you start captions, macOS asks for system audio and microphone access, because Glance listens to both sides unless you choose otherwise. System audio includes sounds from all apps, including notifications. Glance uses only the sources you selected and remembers the selection. Dictation uses the microphone only while you dictate, and its audio is never saved.

Glance keeps temporary audio buffers in memory and discards them as it processes them. It retains the transcript in memory until you clear it, successfully start another session or quit. [History](#translate-a-selection-and-dictate) keeps recent translations in memory across sessions until you clear it or quit. Nothing is written to disk unless you choose **Save…** or turn on **Save to files**. If startup fails or you cancel during **Starting…**, the previous transcript stays available. Copy sends text to the system clipboard and Save writes a file you select. Both the caption overlay and transcript window can be visible during screen sharing.

This is an early version. Automatic language selection works best with distinct pauses. It can miss short turns, overlapping speakers and mid-sentence switches. Partial words and numbers may change. Draft translations can change as Glance hears more of the sentence. Expect errors with accents, jargon and names. If contributing, please use synthetic or consented samples without sensitive information.

## Build from source

Install Xcode Command Line Tools, [Blood 0.0.25](https://github.com/anomalyco/blood), a recent stable Rust toolchain with Cargo, CMake, Git and Python 3. The build expects Blood's standard binary installation with its license files. On this release we tested Rust 1.93.1.

```sh
git clone https://github.com/nirtamir2/glance.git
cd glance
make test
make run
```

The first build downloads pinned engine sources and model snapshots, checks model hashes and builds the native libraries. Subsequent builds reuse `.deps`. Run `make zip` to produce a locally signed archive. See [Mac releases](#mac-releases) for distribution builds. `make clean` removes build products. The smoke tests download their language packs into `build/test-models` and use the web demo and synthetic speech from macOS voices. The bilingual test runs if Carmit is installed.

## How it works

[Blood](src) owns the session, draft stability, translation scheduling, event handling and transcript export. [AppKit](mac/Host.m) draws the overlay, [menu controls](mac/Controls.m) and [transcript reader](mac/Transcript.m). [Saved transcripts](mac/Saving.m) are append-only files. [Quick actions](mac/QuickActions.m) translate a selection and dictate with the same engines, loaded on first use. [Dictation](mac/DictationText.m) translates each completed phrase in order and skips superseded drafts. The [audio engine](mac/Audio.m) uses a Core Audio process tap for Mac sound and an AVAudioEngine input tap for the microphone. Each has a bounded ring buffer. A worker resamples the selected inputs to 16 kHz mono and aligns the separate streams for echo detection. Dictation shares the microphone tap with captions and has its own recognizer. [TinyASR and TinyLID](mac/Speech.m) handle streaming recognition and optional language detection. [SentencePiece and CTranslate2](mac/Translate.cc) run the selected OPUS-MT models on a separate queue.

The interactive [landing page](site) plays a nine-second [Spanish conversation](site/demo.mp3) synthesized with Kokoro. The Spanish captions and English translations are scripted for the demo. The Spanish smoke test also feeds this recording to the actual recognition and translation engines. Drag the waveform or use the arrow keys to revisit a phrase. The page never accesses your microphone or system audio.

Run `make test-audio` to check mixing with synthetic inputs and `make test-saving` to check transcript files in a temporary folder. Run `make test-overlay` in a graphical macOS session to check the menu, transcript reader and caption placement and render example panels into `build/`. It also tests hold and tap dictation with simulated speech events, a private clipboard and no system keystrokes. Run `make test-site` with uv and Chrome installed to exercise the local demo, keyboard navigation, motion preferences and responsive layouts.

## Mac releases

Run `make test-overlay test-site` and `bash scripts/release-mac.sh` from a clean revision with Xcode and uv installed. Set `SIGN_IDENTITY` to the Developer ID Application identity and `NOTARY_PROFILE` to the notarytool profile. The Sparkle signing key for `com.nirtamir.glance.captions` lives in the maintainer’s login Keychain. The script checks its public key before signing. Keep that key backed up privately.

Increment both version strings for each release. Attach `Glance.dmg`, `Glance.zip`, their SHA-256 files and `appcast.xml` from `build/release` together to the matching GitHub release (tag `v<version>`). Publish it as latest only after verifying all five files. Keep the signed feed unchanged and retain the versioned ZIP for existing clients. Update the Homebrew cask with the DMG checksum.

## License

Glance is [MIT licensed](LICENSE). See [third-party licenses and model credits](THIRD_PARTY.md) for the bundled components.
