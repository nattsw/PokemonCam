# PokemonCam

A macOS virtual camera that turns you into an animated **Ditto** on video calls when you hold a red-and-white Poké Ball up to your webcam.

Use **PokemonCam** as your camera in Zoom, Google Meet, FaceTime, or any app that supports macOS virtual cameras.

## How it works

1. **Open PokemonCam** from `/Applications/PokemonCam.app`. It automatically installs/updates the virtual camera extension and connects the live preview.
2. **Pick PokemonCam** as your camera in your meeting app.
3. **Hold up a Poké Ball** for about 0.6 seconds with the red half on top and the center button facing the camera.
4. **Lower it, then hold it up again** whenever you want to transform back into yourself.

### Styles

Use the **Full Ditto / Face only** switcher in the PokemonCam window to change styles live:

- **Full Ditto** (default): Removes your silhouette from the frame and replaces you with a plush lavender Ditto seated at the bottom of the screen that leans, tilts, scales with your distance, and reacts to your face.
- **Face only**: Keeps your real hair, body, and room, erases your face (glasses and all), and puts Ditto's dot eyes and reactive expressions right onto your face.

## Expressions

Right after transforming into Ditto, keep a relaxed neutral face for ~0.5 seconds so PokemonCam calibrates to your resting features. From there, Ditto mirrors 8 reactions:

| Ditto | Expression & how to trigger |
| :---: | :--- |
| <img src="docs/expressions/neutral.png" width="220" alt="Neutral Ditto"> | **Neutral**<br>Relaxed resting face with eyes open and mouth closed. |
| <img src="docs/expressions/mild-smile.png" width="220" alt="Mild Smile Ditto"> | **Mild Smile (Shy)**<br>Gentle smile—mouth stretches slightly wider with corners lifted. |
| <img src="docs/expressions/big-smile.png" width="220" alt="Big Smile Ditto"> | **Big Smile (Joy)**<br>Big wide grin with high lifted corners (works with teeth showing too). |
| <img src="docs/expressions/smile-eyes-closed.png" width="220" alt="Smile and Eyes Closed Ditto"> | **Smile & Eyes Closed**<br>Hold a gentle smile while keeping both eyes closed for **2 seconds**. |
| <img src="docs/expressions/sleepy.png" width="220" alt="Sleepy Ditto"> | **Sleepy**<br>Relaxed (not smiling) with both eyes closed for **2 seconds**. |
| <img src="docs/expressions/angry.png" width="220" alt="Angry Ditto"> | **Angry**<br>Furrow/lower your eyebrows toward your eyes and/or frown with mouth corners turned down. |
| <img src="docs/expressions/shocked.png" width="220" alt="Shocked Ditto"> | **Shocked (`:O`)**<br>Open your mouth wide with your tongue kept back so the inside of your mouth is dark. |
| <img src="docs/expressions/tongue.png" width="220" alt="Tongue Ditto"> | **Tongue (`:P`)**<br>Part your lips and stick your tongue out straight forward over your lower lip so bright pink/red fills the lower mouth. |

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

You can test trigger detection and render still previews + expression sheets without touching the camera extension:

```sh
./build/Debug/ditto-preview testdata/synthetic-face.jpg out path/to/pokeball.png
```

This writes transition frames (`ditto-040.png`, `ditto-075.png`, `ditto-100.png`) and a full expression contact sheet (`sheet-full-body.png`, plus `sheet-face-only.png` when a face is detected).
