# Debugging mission scripts

`openreliant debug` stops the script of a mission at breakpoints. It steps through the script one
statement at a time. It shows where the script stopped and the values that the script holds.

The debugger talks to the game through the editor link. The original used this link for its own mission
editor and script debugger. Warthog made these tools with the game but never released them
([The editor link](../engine/editor-link.md)). Thus, you must start the game with `--editor-link`.

This debugger is small. It shows what the link can do.
[OpenReliant Editor](https://github.com/OpenReliant/openreliant-editor) is a full mission editor and
debugger. It talks to the game through the same link ([Clients](../engine/editor-link.md#clients)).

## Starting it

Start the debugger in a terminal:

```bash
openreliant debug
```

Then start the game with `--editor-link`. This example starts mission 0, the sandbox of OpenReliant:

```bash
openreliant --editor-link --mission 0
```

The debugger waits for the game. When the game closes, the debugger waits for the game again. The game listens only on the
address of this computer, at port 22539. `--editor-link-port` changes the port of the game. `--port` changes the port of the
debugger ([Configuration](configuration.md)).

## A session

If you set a breakpoint before the game starts, it stops the start part of the mission. Then `list` shows the part.
The statements have numbers. `>` shows where the script stopped, and `*` shows each breakpoint:

```text
Waiting for a game at 127.0.0.1:22539. Type help for the commands.
(debug) break 0
Breakpoint 1, 0:1: for the next mission
Connected to StarLancer, OpenReliant x.y.z.
Mission 0 starts (mission0.dte).
1 of 1 breakpoints are in its script.
Stopped at 4, statement 1 of part 0, (F)Start:
       4  21 03       command   CreateFlightGroup
(debug) list
part 0, (F)Start
           2  2d 01       push_flight_group   1
>*   1     4  21 03       command   CreateFlightGroup
           6  2d 00       push_flight_group   0
     2     8  21 03       command   CreateFlightGroup
...
(debug) step
Stopped at 8, statement 2 of part 0, (F)Start:
       8  21 03       command   CreateFlightGroup
(debug) delete
The breakpoints are gone.
(debug) continue
```

## Commands

| Command | What it does |
|---|---|
| `parts [<text>]` | Lists the parts of the mission, or the parts whose names contain the text |
| `list [<part>]` | Shows the instructions of a part, with numbered statements. Without a part, it shows the routine where the script stopped |
| `break <part>[:<n>]` | Stops before statement `n` of a part. The default is the first statement |
| `break @<offset>` | Stops before the byte at that offset in the script |
| `breaks` | Lists the breakpoints, and where each one stops in the current mission |
| `delete [<n>]` | Removes breakpoint `n`, or all the breakpoints |
| `continue`, `c` | Lets the script run to the next breakpoint |
| `step`, `s` | Runs to the next statement |
| `next`, `n` | Runs to the next statement, and does not stop in the parts that it calls |
| `pause`, `resume` | Pauses the mission, or lets it continue |
| `run <part>` | Runs a part immediately, on a new thread |
| `where` | Shows where the script stopped |
| `state` | Shows the clock of the script, its threads, the globals of the mission, and the game variables that are not 0 |
| `quit`, `q` | Quits, and lets the script continue |

To name a part, give its number, its name, or a piece of its name, as `parts` lists them. Letter case is not important.

## Breakpoints and statements

A statement ends with the instruction where the script stops: a store, a command, a call, a
conditional branch, a return or a spawn. The instructions that push its operands come before it. `list`
gives numbers to the statements at these instructions. `break <part>:<n>` stops before the `n`th statement.

Breakpoints stay set from one mission to the next. When a mission starts, the game sends the file of the mission to the debugger.
The game then waits until the debugger puts the breakpoints in the script. Only then do the
start parts run. Thus, a breakpoint that you set before the game starts can stop the start parts. Each attempt at a
mission reads the file again, and the debugger puts the breakpoints in it again. If the mission does not have the part
of a breakpoint, the breakpoint waits for a mission that has this part.

`step` and `next` start from where the script stopped. If the script is running, they stop at the next
statement that any thread runs.

## While the script is stopped

As in the original, a stopped script also stops the work of the mission. The orders of the ships, the
controls, the other threads of the script, its timers and its clock wait. The ships continue to fly as their
last orders tell them. `pause` stops all of the mission, which includes the ships. A stopped start part stops
the start of the mission. The game shows its loading screen until the script continues.

The game continues to play while the window of the debugger has the focus. When you quit the debugger, the
script continues.
