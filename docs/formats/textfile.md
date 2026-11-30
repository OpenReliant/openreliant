# Text files

A text file holds the game's text as plain UTF-8, one entry a line, so that a translator can
change it in any editor ([`formats/textfile.zig`](../../src/formats/textfile.zig)). The format is
OpenReliant's own: the game keeps its text in two modules of strings, `LANGUAGE.DLL` and
`ITACLANG.DLL` ([Fan translations](translations.md)).

`sltool text export <game dir> <dir>` writes three of them from an installed game
([`sltool/text.zig`](../../src/tools/sltool/text.zig)). Mods can't load text files yet
([#1586](https://github.com/OpenReliant/openreliant/issues/1586)), and the display doesn't show
the text of speech lines yet ([#1587](https://github.com/OpenReliant/openreliant/issues/1587)).

## The format

```text
# A comment.
568 = Laser Cannon
90 = " "
1204 = The first line.\nThe second line.
MS1_MOO_001 =
```

- An entry is a key, `=`, and a text. Only the first `=` of a line parts them, so a text can hold
  one.
- Spaces and tabs around the key and around the text don't count. A text in double quotes keeps
  the spaces inside the quotes.
- An entry without a text stands for none, as if the line were not there.
- A line that starts with `#` is a comment, and blank lines are passed over.
- `\n`, `\r`, `\t` and `\\` stand for a line feed, a carriage return, a tab and a backslash. Any
  other backslash stays as it is written.
- Lines end with a line feed, with or without a carriage return before it. A byte order mark at
  the start of the file is passed over.

## The files of an export

| File | Keys | Texts |
|---|---|---|
| `strings.txt` | The ids of `LANGUAGE.DLL`'s strings | The strings |
| `itac.txt` | The ids of `ITACLANG.DLL`'s strings | The strings |
| `subtitles.txt` | The names of the members of `ms_speech\msspeech.hog`, the speech lines | None |

- The strings run from id 1 up to the first one the module lacks or holds empty, which is where
  the game stops reading them (`language_init`, `0x00490DC0`).
- The text comes from the modules' UTF-16, so every letter is kept, whatever code page the game
  reads the module in. For the Russian release, the modules read are its own, `RANGUAGE.DLL` and
  `RTACLANG.DLL` ([Russian release](russian-release.md)).
- `subtitles.txt` lists the lines a mission's script names first, under a comment with the
  mission's number, in the order of the script's parts. A line that several missions say is
  under the first. The lines no script names follow in the order of their names: the ones the
  game says by itself, such as the wingmen's answers, and the briefings'.
- The missions are the files of the game's `missions` folder, and those of `resource.hog` that
  the folder doesn't have.
