# Supported editions

OpenReliant plays these editions of StarLancer. `openreliant install` identifies each edition by the size
of a file. It tells you which edition it found ([Installation](installation.md#releases)).

## Releases

A release is a full copy of the game on its own discs.

| Release | Text | Voices | Movies | Discs | Known by |
|---|---|---|---|---|---|
| English (North America and Europe) | English | English | English | 2 | `LANCER.CAB`, 226,746,308 bytes |
| French | French | French | French | 2 | `LANCER.CAB`, 222,899,028 bytes |
| German | German | German | German | 2 | `LANCER.CAB`, 226,777,854 bytes |
| Russian, by 7 Wolf | Russian | Russian | Coded again at half size | 1 | `setup.EXE`, 639,042,179 bytes |

The English discs from North America and from Europe contain the same game. The Russian release is
not from Microsoft. It is the English game with a translation that its makers added
([The Russian release](../formats/russian-release.md)).

The installer does not know the Japanese release yet
([#1315](https://github.com/OpenReliant/openreliant/issues/1315)). `--force` installs from a disc
that the installer does not know.

## Fan translations

A fan translation replaces the text of an installed game. The voices and the movies of the
release do not change. To add a fan translation, use `--translation`
([Adding a fan translation](installation.md#adding-a-fan-translation)).

| Translation | Text | Voices and movies | Comes as | Known by |
|---|---|---|---|---|
| Spanish, by Clan DLAN | Spanish | The release's | `LANGUAGE.DLL` and `ITACLANG.DLL` | Their sizes: 118,855 and 441,856 bytes |
| Slovak | Slovak | The release's | A program, `StarLancer_SK.exe` | Its size: 495,444 bytes |

OpenReliant reads the files in the Slovak program itself. It never runs the program
([Fan translations](../formats/translations.md)). If the installer does not know a translation, it adds the translation
when the translation comes as the two files.

## Letters

OpenReliant finds the alphabet of the game text from its strings. It draws the text with a font
that has these letters ([Fonts](../formats/fnt.md#outline-fonts)):

| Text | Code page | Font |
|---|---|---|
| English, French, German, Spanish | 1252 | Newtown |
| Slovak | 1250 | Newtown, with the letters it lacks from Play Bold |
| Russian | 1251 | Play Bold |

The words that OpenReliant adds to the screens of the game are in English in all editions.
