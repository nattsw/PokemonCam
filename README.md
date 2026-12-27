# PokemonCam

PokemonCam is a macOS virtual camera. Hold up a Poké Ball on a video call to turn into Ditto, Bulbasaur, Charmander, Squirtle, or Shiny Ditto.

![From left to right: Ditto grinning under flowers, Bulbasaur frowning, Charmander smiling, Squirtle sticking out its tongue, and Shiny Ditto blushing](docs/characters.png)

## Try it on a call

1. [Build and install PokemonCam](#build--install), then open it from Applications. Resize the window to get a larger preview.
2. Select **PokemonCam** as your camera in Zoom, Google Meet, FaceTime, or another app that supports macOS virtual cameras.
3. Choose a **Style** in the preview. Hold a red-and-white Poké Ball up to your webcam for about 0.6 seconds, red side up and button facing the camera.
4. Lower the ball. When you want to turn back, show it again. Your character disappears in a puff of smoke, then the grass slides away.

## Characters and gestures

You can switch characters during a call without reaching for the mouse. While transformed into a full-body character, try these gestures:

| Gesture | What happens |
| --- | --- |
| 👍 Hold a thumbs-up for about half a second | Cycle through **Ditto → Bulbasaur → Charmander → Squirtle → Ditto**. |
| ✌️ Show a peace sign briefly | Switch to **Shiny Ditto**. Show it again to return to your previous character. |

Lower your hand between gestures. You can also pick any character directly in the **Style** selector.

All five characters follow your head movements and mirror your expressions. Bulbasaur's vines sway, Charmander's tail flame flickers, and Squirtle's curled tail wags. Both Dittos wobble as you move.

Choose **Face only** to keep your hair, body, and room in view and put Ditto's eyes and mouth on your face. Hand gestures don't switch characters in this mode.

## Expressions

Keep a relaxed face for the first half second after transforming. PokemonCam uses that as your resting expression. All five characters and **Face only** share these eight expressions, shown here on Ditto:

| Ditto | Expression & how to trigger |
| :---: | :--- |
| <img src="docs/expressions/neutral.png" width="220" alt="Neutral Ditto"> | **Neutral**<br>Relaxed resting face with eyes open and mouth closed. |
| <img src="docs/expressions/mild-smile.png" width="220" alt="Mild Smile Ditto"> | **Mild smile (shy)**<br>Smile gently with the corners of your mouth lifted. |
| <img src="docs/expressions/big-smile.png" width="220" alt="Big Smile Ditto"> | **Big Smile (Joy)**<br>Big wide grin with high lifted corners (works with teeth showing too). |
| <img src="docs/expressions/smile-eyes-closed.png" width="220" alt="Smile and Eyes Closed Ditto"> | **Smile & Eyes Closed**<br>Hold a gentle smile while keeping both eyes closed for **2 seconds**. |
| <img src="docs/expressions/sleepy.png" width="220" alt="Sleepy Ditto"> | **Sleepy**<br>Relaxed (not smiling) with both eyes closed for **2 seconds**. |
| <img src="docs/expressions/angry.png" width="220" alt="Angry Ditto"> | **Angry**<br>Furrow/lower your eyebrows toward your eyes and/or frown with mouth corners turned down. |
| <img src="docs/expressions/shocked.png" width="220" alt="Shocked Ditto"> | **Shocked (`:O`)**<br>Open your mouth wide without smiling or sticking out your tongue. |
| <img src="docs/expressions/tongue.png" width="220" alt="Tongue Ditto"> | **Tongue (`:P`)**<br>Part your lips and stick your tongue out straight forward over your lower lip so bright pink/red fills the lower mouth. |

## Background and privacy

You don't need to step out of frame. While the camera is running, PokemonCam learns the parts of the room you reveal as you move. In full-body modes, it uses those pixels to fill in the space behind you. Areas the camera hasn't seen may still look soft.

PokemonCam keeps the background in memory on your Mac and clears it when the last app stops using the camera. The preview counts as a camera user.

**Calibrate expressions…** is optional and separate from background learning. If you click **Start**, it saves a 30-second silent webcam clip on your Mac for manual tuning. It doesn't upload the clip or change settings automatically.

## Build & install

Requires macOS 14+, Xcode, `xcodegen`, and a paid Apple Developer team to sign the camera extension.

Create `Config/Signing.local.xcconfig` with your team ID. Git ignores this file.

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
```

```sh
./install.sh
```

`install.sh` stops any running PokemonCam app/extension, regenerates the Xcode project, builds `PokemonCam`, `CameraExtension`, and `ditto-preview`, verifies code signing, installs `/Applications/PokemonCam.app`, launches it, and waits until `PokemonCam` is online.

## Offline preview harness

Render still previews and expression sheets without installing or restarting the camera extension:

```sh
./build/Debug/ditto-preview testdata/synthetic-face.jpg out
```

To test the trigger, add a front-facing image of a Poké Ball as the third argument. The tool places it in the frame and reports whether it detected the ball.

The `out` directory contains transition frames and an expression sheet for each character: `sheet-full-body.png`, `sheet-bulbasaur.png`, `sheet-charmander.png`, `sheet-squirtle.png`, and `sheet-shiny.png`. If the tool detects a face, it also writes `sheet-face-only.png`.
