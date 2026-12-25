# Burnish

> [English version](README.md)

Burnish nettoie et agrandit vos images sur votre Mac. Il enlève le bruit et les traces de compression, rend les contours plus nets et agrandit les images jusqu’à quatre fois. Tout se passe sur votre Mac : aucun compte, aucun envoi.

Burnish traite aussi un dossier entier ou les médias d’une bibliothèque ES-DE : choisissez ce que reçoit chaque type d’image, comparez les résultats avant et après, puis mettez les bons en place. Les originaux sont d’abord sauvegardés, et vous pouvez les remettre à tout moment.

La version 0.1.0 est en cours de développement et il n’y a pas encore de téléchargement. À sa sortie, elle sera sur [releases/latest](https://github.com/matguitarist/Burnish/releases/latest). macOS 26 ou plus récent, puce Apple.

## Compiler

```zsh
tools/convert_model.py   # seulement si Models/Clean.mlpackage est absent ; demande uv
./build.sh --open        # compile, signe et installe ~/Applications/Burnish.app, puis l’ouvre
swift test --scratch-path ~/Library/Developer/Burnish/test-build
tools/selftest.sh
```

## Remerciements

La méthode Nettoyer utilise [Real-ESRGAN](https://github.com/xinntao/Real-ESRGAN) de Xintao Wang et autres (BSD-3-Clause), converti en Core ML. Sa licence se trouve dans [Models/LICENSE-Real-ESRGAN](Models/LICENSE-Real-ESRGAN).

## Licence

[MIT](LICENSE).
