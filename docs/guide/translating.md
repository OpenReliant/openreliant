# Translating the game

This page shows how to translate StarLancer's text into your language, and how to add subtitles
for what is said on the radio. You need no programming: a translation is a folder with a few text
files in it, which OpenReliant loads as a mod.

What you can translate:

- **The game's text**: the menus, the flight display, and the names of ships and weapons.
- **The ITAC's text**: the briefings, the news and the ship database.
- **Subtitles** for the radio's lines, which the game doesn't have by itself.

The voices and the movies stay as your game has them.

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
  Notepad++. A word processor such as Word won't do, because it doesn't save plain text.

## 1. Get the game's text

`sltool` comes with OpenReliant, next to `openreliant`. Open a terminal in OpenReliant's folder
and run it with your game folder and a folder to write into:

```text
sltool text export "C:\Games\StarLancer" my-translation
```

It writes three files into `my-translation`:

| File | What it holds |
|---|---|
| `strings.txt` | The game's text |
| `itac.txt` | The ITAC's text |
| `subtitles.txt` | The name of every line of speech, with no text yet |

## 2. Make the mod's folder

Mods go in a folder called `mods` in the game folder. Make it if it isn't there, and move your
folder into it. The folder's name is the mod's name: keep it short, in plain letters without
spaces, such as `polski`.

Then make a text file called `mod.ini` in your folder, with this in it:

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

The `[Text]` part names your three files. Your game folder now looks like this:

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

Open `strings.txt`. Each line is a number, `=`, and a text:

```text
186 = LOAD GAME
188 = QUIT
```

Change the text after the `=`, and leave the number as it is:

```text
186 = WCZYTAJ GRĘ
188 = WYJŚCIE
```

The rules:

- **Keep the number.** It tells the game which text the line replaces.
- **One text, one line.** Where the text itself has a line break, the file shows `\n`. Keep it, or
  move it to where your text should break.
- **Keep `%s` and `%d`.** The game puts a name or a number there, as in `%s destroyed`. You can
  move them within the text.
- **Keep the quotes** around a text that has them, such as `" "`. They keep the spaces.
- **Skip what you like.** A line you delete, or leave with nothing after the `=`, stays in
  English. You can translate a few lines, try them, and go on.
- **Lines that start with `#`** are notes, which the game doesn't read. You can add your own.
- **Save as UTF-8.** Most editors do. In Notepad, pick UTF-8 under Encoding when you save.

A few things make a translation look right in the game:

- **Keep texts about as long as the English.** The buttons and the displays have little room, and
  a longer text runs over what is next to it.
- **Keep capitals as they are.** A text in capitals is a button or a title.
- **Some texts are in two parts**, each with a number of its own: SINGLE and PLAYER on the main
  menu stand on two lines. Try them in the game to see how they fit together.

`itac.txt` works the same way. Its texts are long, and many have `\n` in them.

## 4. Try it in the game

Start OpenReliant. Your texts show at once.

- A mod is on from the moment it is in the `mods` folder. GAME OPTIONS, then MODS, lists it, and
  turns it off and on.
- The game reads the files as it starts, so quit and start it again after you change them.
- Next to the game's files, `openreliant.log` says what the game did with yours:

  ```text
  warning(mods): polski: strings.txt:57: expected an id, =, and a text
  warning(mods): polski: strings.txt:98: the game has no string 5000
  info(mods): polski: strings.txt gives 1526 of the game's strings
  info(mods): polski: itac.txt gives 1933 of the ITAC's strings
  info(mods): polski: subtitles.txt gives the text of 0 speech lines
  ```

  A warning names the file and the line the game could not use, and why: here line 57 has no
  `=`, and line 98 has a number the game doesn't know. The other lines count the texts it took
  from each file. The count includes the lines you left in English.

## Subtitles

The game shows no text for what is said on the radio. Your mod can add it, in the language of
the voices, as subtitles for the hard of hearing, or in your own.

`subtitles.txt` lists every line of speech by its name, under the mission that says it:

```text
# Mission 1
MS1_MOO_001 =
MS1_VIP_001 =
```

Write what is said after the `=`. While a line plays, the game shows the speaker's name and
your text.

- **A line without a text** shows nothing, so you can do one mission at a time.
- **Long lines.** The game shows two lines of text at most. Split a longer one with `|`: the
  pieces show one after the other, each for as long as its length asks.

  ```text
  MS1_MOO_001 = All fighters, launch when ready. | Good hunting.
  ```

- **Finding a line.** A line's name starts with its mission and its speaker: `MS1_VIP_001` is
  Viper's first line in mission 1. To hear one, extract it from the game's speech archive and
  play it:

  ```text
  sltool speech extract "C:\Games\StarLancer\ms_speech\msspeech.hog" lines
  ```

- **The lines at the end of the file**, under "Lines that no mission's script names", are the
  ones the game says by itself: the wingmen's answers, the carriers' officers, and the
  briefings.
- **Only the radio has subtitles.** The briefings, Enriquez's scenes and the movies show none
  yet ([#1593](https://github.com/OpenReliant/openreliant/issues/1593)).

## Which languages work

The game's text holds the letters of one alphabet at a time, and OpenReliant picks it from the
letters you use:

| Alphabet | Languages, for example |
|---|---|
| Western European | English, French, German, Spanish, Italian, Dutch, Portuguese, the Nordic languages |
| Central European | Polish, Czech, Slovak, Hungarian, Croatian, Slovenian, Romanian |
| Cyrillic | Russian, Ukrainian, Bulgarian, Serbian |

- A letter outside your alphabet shows as `?`, and the log names the line.
- Languages with another script, such as Greek, Turkish, Chinese or Japanese, can't be shown
  yet.
- Keep the game's fonts on the outline fonts, which is how OpenReliant starts. With
  `--bitmap-fonts` or `--original`, the game draws its 1999 fonts, which have only the Western
  European letters.

## When something looks wrong

| What you see | What to do |
|---|---|
| Nothing changed | Check that the folder is in `mods`, that `mod.ini` is in it, and that the mod is on under GAME OPTIONS, MODS. Then read `openreliant.log` |
| The mod isn't listed, and the log says it needs a newer OpenReliant | Update OpenReliant, or check the version after `OpenReliant=` |
| `?` in place of a letter | The letter is outside your alphabet's page. Look for a stray letter from another language, or a curly quote your editor put in |
| The log says a file isn't UTF-8, and none of its text shows | Save the file again as UTF-8 |
| A text runs over what is next to it | Make it shorter |
| A subtitle never shows | Check that the line's name is as the export wrote it, and that `Subtitles=subtitles.txt` is in `mod.ini` |

## Sharing your translation

Your folder is the mod. To pass it on, zip the folder, or pack it into one file that goes
straight into someone's `mods` folder ([Sharing a mod](modding.md#sharing-a-mod)):

```text
sltool hog pack mods\polski polski.hog
```

For everything else a mod can do, see [Modding](modding.md) and its section on
[translations](modding.md#translations).
