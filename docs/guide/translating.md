# Translating the game

This page shows how to translate the text of StarLancer into your language. It also shows how to add subtitles
for the radio. You do not need to know programming. A translation is a folder with some text
files in it. OpenReliant loads this folder as a mod.

What you can translate:

- **The game's text**: the menus, the flight display, and the names of ships and weapons.
- **The ITAC's text**: the briefings, the news and the ship database.
- **Subtitles** for the lines on the radio. The game does not have these subtitles itself.

The voices and the movies do not change.

- [What you need](#what-you-need)
- [1. Get the game's text](#1-get-the-games-text)
- [2. Make the mod's folder](#2-make-the-mods-folder)
- [3. Translate](#3-translate)
- [4. Try it in the game](#4-try-it-in-the-game)
- [Subtitles](#subtitles)
- [Which languages work](#which-languages-work)
- [When something looks wrong](#when-something-looks-wrong)
- [Sharing your translation](#sharing-your-translation)

## What you need

- OpenReliant 1.1.0-rc.5 or later, with the game installed ([Installation](installation.md)).
- A plain text editor, such as Notepad on Windows, TextEdit in plain text mode on a Mac, or
  Notepad++. Do not use a word processor such as Word, because it does not save plain text.

## 1. Get the game's text

`sltool` comes with OpenReliant, next to `openreliant`. Open a terminal in the folder of OpenReliant.
Run `sltool` with your game folder and an output folder:

```text
sltool text export "C:\Games\StarLancer" my-translation
```

It writes three files into `my-translation`:

| File | What it contains |
|---|---|
| `strings.txt` | The game's text |
| `itac.txt` | The ITAC's text |
| `subtitles.txt` | The name of every line of speech, with no text yet |

## 2. Make the mod's folder

Mods go in a folder with the name `mods` in the game folder. If this folder does not exist, make it. Move your
folder into it. The name of the folder is the name of the mod. Use a short name with plain letters and no
spaces, such as `polski`.

Then make a text file with the name `mod.ini` in your folder. Put this text in it:

```ini
[Mod]
Name=Polski
Version=0.1
Author=Your name
Description=StarLancer in Polish.
OpenReliant=1.1.0-rc.5

[Text]
Strings=strings.txt
Itac=itac.txt
Subtitles=subtitles.txt
```

The `[Text]` part gives the names of your three files. Your game folder now looks like this:

```text
StarLancer/
  resource.hog
  mods/
    polski/
      mod.ini
      strings.txt
      itac.txt
      subtitles.txt
```

## 3. Translate

Open `strings.txt`. Each line has a number, `=`, and a text:

```text
186 = LOAD GAME
188 = QUIT
```

Change the text after the `=`. Do not change the number:

```text
186 = WCZYTAJ GRĘ
188 = WYJŚCIE
```

The rules:

- **Keep the number.** It tells the game which text the line replaces.
- **One text, one line.** If the text has a line break, the file shows `\n`. Keep it, or
  move it to the place where your text must break.
- **Keep `%s` and `%d`.** The game puts a name or a number there, as in `%s destroyed`. You can
  move them in the text.
- **Keep the quotes** around a text that has them, such as `" "`. The quotes keep the spaces.
- **You can skip lines.** If you delete a line, or leave nothing after the `=`, the line stays in
  English. You can translate some lines, try them, and then continue.
- **Lines that start with `#`** are notes. The game does not read them. You can add your own notes.
- **Save as UTF-8.** Most editors do this. In Notepad, when you save, select UTF-8 under Encoding.

These rules make a translation look correct in the game:

- **Keep texts approximately as long as the English.** The buttons and the displays have little space.
  A longer text goes over the items next to it.
- **Do not change the capital letters.** A text in capital letters is a button or a title.
- **Some texts are in two parts**, and each part has its own number. For example, SINGLE and PLAYER on the main
  menu are on two lines. Try them in the game to see how they fit together.

At the end of `strings.txt` are the texts that OpenReliant adds to the menus, such as the graphics
options. These lines have a name where the others have a number:

```text
settings.video.shadows = SHADOWS
settings.value.off = OFF
```

Translate them in the same way. Change the text after the `=`, and keep the name.

Some of these texts have `{1}` or `{2}` in them, as in `modes.campaign = CAMPAIGN, MISSION {1} OF {2}`.
The game puts a name or a number there. Keep them, and move them to where your language wants them.

`itac.txt` works in the same way. Its texts are long, and many of them contain `\n`.

## 4. Try it in the game

Start OpenReliant. Your texts show immediately.

- A mod is on when it is in the `mods` folder. GAME OPTIONS, then MODS, lists the mod. There, you can
  turn it off and on.
- The game reads the files when it starts. Thus, after you change them, quit the game and start it again.
- `openreliant.log` is next to the files of the game. It tells you what the game did with your files:

  ```text
  warning(mods): polski: strings.txt:57: expected an id, =, and a text
  warning(mods): polski: strings.txt:98: the game has no string 5000
  info(mods): polski: strings.txt gives 1526 of the game's strings
  info(mods): polski: itac.txt gives 1933 of the ITAC's strings
  info(mods): polski: subtitles.txt gives the text of 0 speech lines
  ```

  A warning gives the file and the line that the game could not use, and the reason. Here, line 57 has no
  `=`, and line 98 has a number that the game does not know. The other lines give the number of texts that the game took
  from each file. This number includes the lines that you left in English.

## Subtitles

The game shows no text for the speech on the radio. Your mod can add this text. You can write it in the language of
the voices, as subtitles for the hard of hearing, or in your own language.

`subtitles.txt` lists each line of speech by its name, under its mission:

```text
# Mission 1
MS1_MOO_001 =
MS1_VIP_001 =
```

After the `=`, write the words of the line. While a line plays, the game shows the name of the speaker and
your text.

- **A line without a text** shows nothing. Thus, you can do one mission at a time.
- **Long lines.** The game shows a maximum of two lines of text. To split a longer text, use `|`. The
  pieces show one after the other. The time for each piece agrees with its length.

  ```text
  MS1_MOO_001 = All fighters, launch when ready. | Good hunting.
  ```

- **Finding a line.** The name of a line starts with its mission and its speaker. For example, `MS1_VIP_001` is
  the first line of Viper in mission 1. To hear a line, extract it from the speech archive of the game. Then
  play it:

  ```text
  sltool speech extract "C:\Games\StarLancer\ms_speech\msspeech.hog" lines
  ```

- **The lines at the end of the file**, under "Lines that no mission's script names", are the
  lines that the game plays itself: the answers of the wingmen, the officers of the carriers, and the
  briefings.
- **Movies and scenes.** The same file can also give subtitles for the movies, the briefings and the scenes with
  Enriquez. These entries use the file name of the movie or scene and the times of the text
  ([Movies and scenes](modding.md#movies-and-scenes)).

## Which languages work

The text of the game contains the letters of one alphabet at a time. OpenReliant selects the alphabet from the
letters that you use:

| Alphabet | Languages, for example |
|---|---|
| Western European | English, French, German, Spanish, Italian, Dutch, Portuguese, the Nordic languages |
| Central European | Polish, Czech, Slovak, Hungarian, Croatian, Slovenian, Romanian |
| Cyrillic | Russian, Ukrainian, Bulgarian, Serbian |

- A letter that is not in your alphabet shows as `?`. The log gives the line.
- The game cannot show languages with a different script, such as Greek, Turkish, Chinese or Japanese,
  yet.
- Keep the outline fonts for the game. OpenReliant uses them by default. With
  `--bitmap-fonts` or `--original`, the game draws its 1999 fonts. These fonts have only the Western
  European letters.

## When something looks wrong

| What you see | What to do |
|---|---|
| Nothing changed | Make sure that the folder is in `mods` and that `mod.ini` is in the folder. Make sure that the mod is on under GAME OPTIONS, MODS. Then read `openreliant.log` |
| The mod is not in the list, and the log says that it needs a newer OpenReliant | Update OpenReliant, or make sure that the version after `OpenReliant=` is correct |
| `?` in place of a letter | The letter is not on the page of your alphabet. Look for a letter from a different language, or for a curly quote from your editor |
| The log says that a file is not UTF-8, and none of its text shows | Save the file again as UTF-8 |
| A text goes over the items next to it | Make the text shorter |
| A subtitle never shows | Make sure that the name of the line is the same as in the export. Make sure that `Subtitles=subtitles.txt` is in `mod.ini` |

## Sharing your translation

Your folder is the mod. To give it to other persons, zip the folder. You can also pack it into one file. Another person then puts this file
directly into their `mods` folder ([Sharing a mod](modding.md#sharing-a-mod)):

```text
sltool hog pack mods\polski polski.hog
```

For all the other things that a mod can do, see [Modding](modding.md) and its section on
[translations](modding.md#translations).
