# Takebox

<img src="docs/main.png" width="49%" alt="VO Recorder with a list of takes"> <img src="docs/recording.png" width="49%" alt="VO Recorder while recording">

VO Recorder is a small macOS app for recording voice-over takes straight into a folder. Pick a folder and a microphone, press R to record, Space to listen back, and Cmd+Backspace to move a bad take to the Trash.

Every take is saved as its own WAV file (mono, 24-bit, 48 kHz) named take_001.wav, take_002.wav and so on. The idea is to hand the folder to an AI tool or an editor afterwards to transcribe, rename and pick the best takes.

It was made for a DJI Mic receiver connected over USB-C, but any input that macOS sees will work. If the receiver sends stereo, the app mixes each take down to mono and leaves out a channel that is silent.

The interface is in English, Ukrainian, Russian, Spanish and Portuguese and follows the system language.

## Install

Download the zip from the [latest release](https://github.com/RomanZubriychuk/takebox/releases/latest), unzip it and move VO Recorder to the Applications folder. It needs macOS 14 or later and runs on Apple Silicon and Intel Macs.

The app is not notarized by Apple, so the first time you open it macOS says it could not verify the app and refuses to open it. Close that message, open System Settings, go to Privacy & Security, scroll down and click Open Anyway next to VO Recorder, then confirm. After that it opens like any other app. macOS will also ask for access to the microphone, which the app needs to record.

## Build

You need macOS 14 or later and the Xcode command line tools.

```
./build.sh
```

The app ends up in build/VO Recorder.app, and the same app packed for a release in build/VO-Recorder-1.0.zip. Copy the app to Applications and open it. The script signs the app with your Apple Development certificate if you have one, so macOS asks for microphone access only once. Without a certificate it uses an ad hoc signature, and macOS will ask again after every rebuild.
