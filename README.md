# Geleya

Geleya is a Mac app in the spirit of ChatGPT Skydive. You type or say what you want, Gemini looks at the screen, and Geleya can either point at the next control or carry out the clicks and typing for you.

It is an independent app built on the Gemini API. It is not affiliated with OpenAI or Google.

## What it does

- **Guide** mode circles the control you should use and explains the next step.
- **Act** mode opens apps, clicks, types, scrolls, and uses keyboard shortcuts.
- Voice and text requests, spoken replies, and on-screen annotations.
- A floating control panel, a menu bar item, Control-Space to show the panel, and Escape twice to stop.
- Confirmation before consequential actions such as sending, deleting, or paying.
- The Gemini API key is stored in the macOS Keychain.

## Requirements

- macOS 14 or later
- A [Gemini API key](https://aistudio.google.com/apikey)
- Screen Recording permission, so Geleya can see the display
- Accessibility permission, so Act mode can click and type
- Microphone and Speech Recognition permission, if you want to talk to Geleya

While a task is running, Geleya sends screenshots of the main display to the Gemini API. Stop a task with Stop, Escape twice, or by using the pointer yourself.

## Build and run

```bash
cd Glide
chmod +x Scripts/build-app.sh
./Scripts/build-app.sh
open dist/Geleya.app
```

On first launch, paste your Gemini API key. Then grant the permissions listed in Settings.

The default model is `gemini-4-hydrogen`. You can switch models in Settings if your key does not have access to that model.

## Tests

```bash
cd Glide
swift test
```

## Limits

- Geleya currently captures and controls the main display.
- It cannot match a vendor computer-use stack that streams live video. Each step uses a fresh screenshot and the Gemini Computer Use loop.
- Watch the screen while Act mode is running. The model can misread a control.
