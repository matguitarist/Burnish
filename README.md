# Burnish

> [Version française](README.fr.md)

Burnish cleans up and enlarges pictures on your Mac. It removes noise and compression, sharpens edges and makes pictures up to four times larger. Everything runs on your Mac: no account, no upload.

It can also go through a whole folder, or the media of an ES-DE library: choose what each kind of picture gets, look at the results before and after, then put the good ones in place. The originals are saved first, and you can put them back at any time.

Version 0.1.0 is being built and there is no download yet. When it ships, it will be at [releases/latest](https://github.com/matguitarist/Burnish/releases/latest). macOS 26 or later, Apple silicon.

## Build

```zsh
tools/convert_model.py   # only if Models/Clean.mlpackage is missing; needs uv
./build.sh --open        # builds, signs, and installs ~/Applications/Burnish.app, then opens it
swift test --scratch-path ~/Library/Developer/Burnish/test-build
tools/selftest.sh
```

## Credits

The Clean method uses [Real-ESRGAN](https://github.com/xinntao/Real-ESRGAN) by Xintao Wang and others (BSD-3-Clause), converted to Core ML. Its license is in [Models/LICENSE-Real-ESRGAN](Models/LICENSE-Real-ESRGAN).

## License

[MIT](LICENSE).
