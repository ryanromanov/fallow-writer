<img src="docs/images/icon.png" width="96" height="96" alt="Fallow's icon: a field of brown soil under a pale sky with a soft sun.">

# Fallow

A quiet place to write. Fallow is a native macOS app for distraction-free writing: just your words in a centered column on a soft background. The window's controls fade away while you type and come back when you move the mouse.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/writing-dark.png">
  <img alt="Fallow's writing window: three short paragraphs in a serif typeface on a warm, paper-colored background, with the document name and word count faint at the bottom." src="docs/images/writing-light.png">
</picture>

## Install
With [Homebrew](https://brew.sh):

```sh
brew install --cask ryanromanov/tap/fallow-writer
```

Or download the latest `Fallow-x.y.z.zip` from [Releases](https://github.com/ryanromanov/fallow-writer/releases), unzip it, and move **Fallow** to Applications. Each release is signed and notarized by Apple. Fallow runs on macOS 13 or later, on Apple Silicon and Intel Macs.

## Features
- Plain text and Markdown files (`.txt`, `.md`), with autosave and version history
- Bold and italic (⌘B, ⌘I) that look bold and italic as you write. The file stays plain text, with Markdown's `**bold**` and `*italic*` marks, and you can type the marks yourself. Exports have real bold and italics, from plain text files too
- A centered writing column with typewriter scrolling, so the line you're typing stays in the middle of the window
- Serif, sans serif or monospaced type (the system's own fonts), adjustable size and line spacing
- Light and dark appearance, and native full screen (⌃⌘F)
- Five scenes behind the text: **Paper**, **Dusk**, **Mist** and **Meadow**, soft color washes that each have a light and a dark version, and **Drift**, a slow chromotherapy loop that blends from one scene to the next while you write
- A live word count
- Letters settle softly into place as you type (View › Animate Typing; off when Reduce Motion is on)
- Ambient sound, all generated live with nothing recorded: **Low Field**, a warm, slowly shifting drone, or **Wind**, gusts moving across an open field
- **Marimba** keystroke sounds: soft wooden notes on a pentatonic scale, so typing makes gentle music. Space, return and delete each have their own sound
- A speaker button in the corner (or ⌃⌘S) opens a small panel for choosing the scene and sounds and setting their volumes. Fallow remembers your choices. ⌃⌘← and ⌃⌘→ step through the scenes, and ⌃⌘↑ and ⌃⌘↓ through the ambient sounds
- Export to PDF, Rich Text and Word, or print, typeset for paper. Markdown comes out formatted, with real headings, emphasis, lists and links
- Sandboxed: Fallow can only open the files you choose

<img alt="The scene and sound panel open above the speaker button: scene set to Paper, ambient sound set to Low Field, keystroke sounds set to Marimba, each sound with a volume slider." src="docs/images/sound-panel.png">

Coming later: more sounds and scenes.

## Building
Fallow is a Swift package and needs no Xcode project. With the Command Line Tools installed (Swift 6 or later), on macOS 13 or later:

```sh
scripts/bundle.sh    # builds Fallow.app
open Fallow.app
scripts/test.sh      # runs the tests
scripts/audition.sh  # renders preview WAVs of the sounds into ./audition
scripts/screenshots.sh  # renders the README's screenshots into docs/images
```

## License
MIT. See [LICENSE](LICENSE).
