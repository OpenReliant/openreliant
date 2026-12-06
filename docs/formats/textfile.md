# Text files

A text file holds the game's text as plain UTF-8, one entry a line, so that a translator can
change it in any editor ([`formats/textfile.zig`](../../src/formats/textfile.zig)). The format is
OpenReliant's own: the game keeps its text in two modules of strings, `LANGUAGE.DLL` and
`ITACLANG.DLL` ([Fan translations](translations.md)).

`sltool text export <game dir> <dir>` writes three of them from an installed game
([`sltool/text.zig`](../../src/tools/sltool/text.zig)), and a mod gives them back translated
([Translations](../guide/modding.md#translations)).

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
| `strings.txt` | The ids of `LANGUAGE.DLL`'s strings, then the names of OpenReliant's own text | The strings, then the English of each named text |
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

## In a mod

A mod names its text files in its manifest's `[Text]` section, under `Strings`, `Itac` and
`Subtitles` (`mods.Text`). They belong to the mod, so they replace no game file of their name
(`Mod.owns`). At start-up OpenReliant reads the files of every mod that is on
([`language/text_files.zig`](../../src/engine/game/language/text_files.zig), `Files.read`), and
lays each kind over the strings of its module (`Files.apply`):

- An entry replaces the string of its id. A later mod's entry replaces an earlier mod's.
- In a `Strings` file, an entry whose key is a name, such as `settings.video.shadows`, replaces
  OpenReliant's own text of that name (`Files.named`, `Language.named`). The names are those of
  `menus.named_text`: lower-case words joined by full stops, so that none reads as an id. The log
  names an entry whose name OpenReliant has no text for.
- The log names the mod, the file and the line of an entry it can't use: a line that isn't an
  entry, or a key that isn't the id of one of the module's strings.
- A text is cut to the 998 characters the game reads of a string (`language.max_length`).
- A file that isn't UTF-8 is left out whole.

The page the strings are in is the one the module's own text needs
([The code page](translations.md#the-code-page)), raised to the one the files' text needs
(`Files.page`, `Page.with`): Cyrillic wins over Central European, which wins over Western. The
module's strings are converted to that page from their UTF-16 (`Language.loadIn`), and so is
each file's text. A letter the page lacks becomes a question mark, and the log says how many a
text lost.

The `Subtitles` files become one table of the lines' text by name (`Files.subtitles`,
`text_files.subtitles`), in the game's page, which the radio reads as a line starts
([The subtitle](../engine/hud.md#the-subtitle)). In a text, `|` parts the pieces that show one
after the other.

An entry whose name holds `@` is a cue of a movie or a scene instead: the file's name, `@`, and a
time span in seconds, `from-to` or `from` (`Subtitles.Span`), such as `new_m01.bik@4.78-7.12`.
The cues of each file are kept by its name in lower case, sorted by start time (`Subtitles.movies`),
and a later mod's cue with the same start replaces an earlier one. A cue without an end shows
until the next one starts. A span that can't be read, or that ends before it starts, is logged
and skipped. `Subtitles.cue` gives the text for a time:

- A full-screen movie is timed by the frame it shows (`Bink.shownAt`), and the briefing room's
  movie the same way (`Film.shownAt`).
- A scene of Enriquez's, in the induction or on the television's news, is timed by the game's
  clock since its speech started (`cbox.Player.elapsed`).

**Improvement:** the original takes its text from the two modules alone.
