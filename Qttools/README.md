# Qttools

Baut das Qt, das Tailor My Videos und DLE gemeinsam benutzen, nach `ExternalLibs/static/qt`. Die Skripte holen Qt und die eingebauten Bibliotheken beim Bauen aus dem Netz, hier liegen nur die Skripte und der macOS-Patch.

## Linux

```
sh build-qt.sh
```

Baut qtbase und qtsvg 6.12.0 als dynamische Bibliotheken, jedes Mal von Grund auf neu. Fest eingebaut sind xcb-util, OpenSSL (im TLS-Plugin), brotli (QtNetwork), xkbcommon und das FreeType von Qt, jeweils mit versteckten Symbolen. Das Skript braucht tar, make, perl, python3, ninja, bison, gcc-14 und g++-14. Die Lizenztexte der eingebauten Bibliotheken legt es nach `static/qt/licenses`, die Qt-Quellen nach `static/share/qt-src`.

## macOS

```
sh build-qt-macos.sh
```

Baut qtbase (mit `qtbase-macos14.patch`) und qtsvg 6.12.1 als Frameworks für macOS 14 und neuer, soweit sie noch fehlen.
