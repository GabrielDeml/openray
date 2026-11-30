# Roadmap

OpenRay aims to cover the basics of a keyboard launcher on macOS, natively and
in the open. It is not trying to match any other launcher feature for feature.

This file says what ships and in what order. How each piece is built is in
[docs/DESIGN.md](docs/DESIGN.md).

## Milestones

Each milestone ends in something usable. The public release sits in the middle
on purpose: people contribute to things they can install.

| # | Milestone | What it adds | Done when |
|---|---|---|---|
| 0 | Foundations | Repo, licence, Xcode app, core Swift package, CI | CI builds a menu-bar app that launches |
| 1 | Launcher shell | Global hotkey, floating panel, search field, keyboard-driven results, a basic settings window for choosing the hotkey | It opens instantly over full-screen apps, on any Space or display, with no focus glitches |
| 2 | App search | App index kept fresh by file-system events, fuzzy matching, ranking by frequency and recency | It replaces Spotlight for launching apps in daily use |
| 3 | Command model | One interface for every feature, action panel (⌘K), the full settings window, launch at login, system commands, quicklinks, the shared permission flow | Adding a command touches no launcher code |
| 4 | First built-ins | Calculator, clipboard history, and the shared path for pasting into the previous app | Both are good enough to replace separate tools |
| 5 | Quick AI | Ask from the launcher, streamed answers, follow-ups | A question typed in the launcher gets a streamed answer using the user's own API key |
| 6 | Public v0.1 | Signing, notarisation, auto-update, Homebrew cask, demo, contributor guide | A stranger installs it with one command and it updates itself |
| 7 | More built-ins | Window management, Lock Screen, file search on its own "Search Files" screen, snippets | Each ships as its own release |
| 8 | Script commands | Scripts in a folder show up as commands, running silently or in a full-output view, with up to three text arguments | A shell script dropped in the folder runs from the launcher and shows its output |
| 9 | Command hotkeys | A global hotkey of its own for any command | A hotkey set in Settings runs its command from any app |
| 10 | Emoji picker | A grid of emoji searched by name and keyword, with the most used first, a skin tone and paste into the app in front | One hotkey opens the grid over any app, and Return pastes the emoji that typing found into that app |

Milestone 4 has a gate: clipboard history does not start until the pasteboard
privacy experiment under [Open questions](#open-questions) has been run.

### Where it stands

Milestones 0 to 3 and 5 are built, and of milestone 4 the calculator and the
paste path. Clipboard history still waits for the experiment.

Milestone 6 is built as far as it can be without an Apple Developer account:
the updater, the release job, the Homebrew cask and the contributor guide are
in the repository, and nothing has been released. Its test, a stranger
installing OpenRay with one command, is met once the maintainer has worked
through [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) and pushed the first tag.
The demo is on that list too.

Milestone 7 is built and not released: window management, Lock Screen,
snippets and file search. They were built without moving a real window,
locking the screen, pasting a snippet or searching a real home folder, so
they have their own blocks of manual checks in the release checklist. Each of
the three features can ship as a release of its own. A snippet's
`{clipboard}` placeholder does not wait for clipboard history: it reads the
clipboard once, when the snippet is pasted.

Milestone 8 is built and not released: a script in the Scripts folder, or in
a folder added in Settings, shows up as a command without a restart, runs
silently or with its output on a screen, and takes up to three text
arguments. It was built without launching OpenRay and without starting a
login shell: the only scripts that ever ran were ones its tests wrote for
themselves, in temporary folders. So its test, a script dropped in the folder
that runs from the launcher and shows its output, has not been met by a
person yet. The tests cover the pieces: finding the script, running it and
what the screens do with its output. Seeing them work together is a block of
manual checks in the release checklist.

Milestone 9 is built and not released: any app or command can be given a
global hotkey in Settings › Commands, and pressing it does what Return on
the item does, without the launcher being opened first. The launcher comes up
only where the command needs it: to ask before Shut Down, or for the text a
quicklink or a script takes. It was built without registering a hotkey with
macOS and without pressing a key, so its test, a hotkey set in Settings that
runs its command from any app, has not been met by a person yet. The tests
cover which chords are taken and refused, when a hotkey is registered and
what a press does to the launcher, all against stand-ins for macOS. That a
key pressed in another app arrives at all is the first of its manual checks
in the release checklist. Until this milestone the design listed hotkeys for
single commands as something OpenRay would not do.

Milestone 10 is built and not released: "Search Emoji" opens a grid of every
emoji the Mac can draw, filtered by name and keyword as you type, with the
emoji you pick most at the top, the arrow keys moving in both directions, a
skin tone chosen in Settings › Emoji, and Return pasting the selected emoji
into the app you were in. Given a hotkey in Settings › Commands it opens
straight onto the grid, and Esc then goes back to that app. The emoji and
their keywords come from Unicode's and CLDR's files, made into a file that
ships with the app. The Core tests and the benchmarks ran, the app was
built in Debug and in Release, the generator ran on the downloaded Unicode
files, and the check of which emoji the system font draws ran on its own on
macOS 27.0.1. An optimised build was then run to time the picker and to
take pictures of its own panel: the grid, the selection, scrolling, the
searches "heart" and "flag un", the empty state and the action panel were
seen, and opening it took 26 to 45 ms from the call that shows the panel to
the end of a forced display, timed inside the app and not as frames on
screen. No emoji has been pasted, nothing
clicked, no real hotkey pressed, and neither VoiceOver nor the Emoji pane
tried, so its test, one hotkey that opens the grid and a Return that
pastes, has not been met by a person yet. Seeing it
is a block of manual checks in the release checklist. For the grid the
launcher learnt something new: until this milestone ← and → only ever moved
the caret in the search field, and a screen can now take them.

## Built ahead of the feature that needs it

Some shared pieces land earlier than the first feature that uses them, so that
later milestones extend them and never replace them.

| Piece | Built in | First needed by |
|---|---|---|
| Result and action types in their final shape | 1 | App search (2), command model (3) |
| Preferences store | 1 | Every later milestone |
| Shared permission flow | 3 | System commands (3), paste (4), window management (7) |
| List and custom screens inside the panel | 3 | Quick AI (5), snippets and file search (7), clipboard history (4), scripts (8) |
| A hotkey registrar for more than one hotkey | 1 | Command hotkeys (9) |
| Shared paste path | 4 | Quick AI (5), snippets and Lock Screen (7) |

## Architecture

- **Layout:** a thin Xcode app target, with matching, ranking, the command
  model and storage in the `OpenRayCore` Swift package so they can be tested
  without launching the app.
- **Window:** a non-activating `NSPanel` hosting SwiftUI content.
- **Hotkey:** Carbon's `RegisterEventHotKey`, which needs no permission
  prompt, for the launcher and for the hotkeys of commands.
- **Storage:** SQLite for usage ranking, clipboard history, snippets and the
  hotkeys of commands.
- **Distribution:** not sandboxed and outside the Mac App Store, because window
  management and unrestricted file search cannot work in the sandbox.
- **Commands:** built-in features own their SwiftUI views and plug into the
  launcher through one shared interface.
- **Minimum macOS 26.**

## Quick AI

- The first provider is the Claude API with the user's own key. It sits behind
  a small provider protocol so others (for example local models through
  Ollama) can be added without changing how the chat works.
- The key is stored in the macOS Keychain, never in a file.
- Not in the first version: saved chat history, custom AI commands, attaching
  files or screenshots.

## Out of scope for now

- A third-party extension API or extension store
- Compatibility with other launchers' extensions
- Cloud sync, team features, theming
- File results blended into the main search list
- Inline script output and scripts that refresh in the background
- Snippet expansion while typing in other apps
- Currency conversion in the calculator
- Key sequences and hotkey layers, hotkeys that work only in certain apps,
  and changing the launcher's own keys
- Emoji in the main search list, symbols that are not emoji, pinned emoji,
  a category menu, a skin tone for a single paste, pasting several emoji
  without the picker closing, keywords of your own, `:shortcodes:`, putting
  the previous clipboard back after a paste, and emoji names in other
  languages

## Open questions

The full list, with the milestone each must be settled by, is in section 8 of
[docs/DESIGN.md](docs/DESIGN.md). The ones that can change the roadmap:

- **Clipboard privacy (gates milestone 4):** recent macOS versions may show an
  alert when an app reads the pasteboard in the background. Run the experiment
  described in the design doc on macOS 26 and 27 before any clipboard-history
  work. If even polling for changes triggers the alert, clipboard history
  cannot ship as designed. The same experiment says what a snippet with
  `{clipboard}` costs: it is built as a single read at the moment of pasting,
  and whether macOS answers that with its alert has not been tried.
- **File search (milestone 7):** it is built on what Spotlight returns, which
  is a selection of Spotlight's own choosing, and its ranking has only seen
  made-up files. Whether a file with the right name that was not opened for
  months still shows up, and whether macOS asks about the Desktop, Documents
  and Downloads folders when a result is shown, has to be tried on a real
  home folder before the release that carries it.
- **Lock Screen (milestone 7):** the command is built. It presses ⌃⌘Q for
  the user, and whether macOS locks the screen for a key press that an app
  made is still unconfirmed: it has to be tried by hand on macOS 26 and 27.
  If it does not work, the command is removed before the release that would
  carry it. No private API takes its place.
- **Scripts (milestone 8):** a script runs with the environment of the
  user's login shell, which OpenRay asks for by starting that shell once.
  Whether that works with zsh, bash and fish, which app macOS names when a
  script asks for a permission, and whether macOS lets a downloaded script
  run at all could not be tried while it was built. All three have to be
  seen on a Mac before the release that carries script commands.
- **Command hotkeys (milestone 9):** a snippet pasted by its hotkey is pasted
  while the hotkey's own modifier keys are still held down. OpenRay posts
  ⌘V with exactly the modifiers it means, which is believed to be enough,
  and nobody has tried it. If apps see the held keys as well, a paste by
  hotkey has to wait until they are released, and the same goes for Lock
  Screen. Whether macOS sends one press or many for a key that is held is
  the other thing to see before the release that carries command hotkeys.
- **Notarisation (milestone 6):** the release job that signs and notarises is
  written and has never run. It needs a paid Apple Developer account and the
  rest of the one-time setup in [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md)
  before the first tag is pushed.
