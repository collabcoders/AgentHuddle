# Reference video — what it shows (read from frames, 2026-12-25)

Source: Johnny's attachment, 29.9 s, 720x1280, a social reel ("Things I built with Claude Code,
part 1"). Contact sheet: `sheet.jpg` (one frame every 2 s, index top-left). The narration was not
transcribed; burned-in captions are quoted below. On-screen strings are verbatim.

## The widget

A small dark panel in the top-right corner of the Mac screen, lime-green accent.

- Header: `Agent Huddle` + a count badge (`4`), then three icons: speaker (sound), chevron-up
  (collapse), X (close).
- One row per agent: a coloured square-faced robot (blue, pink, orange, purple), a title, a
  status line, a lime progress bar with `N/M Label`. At the right of each row: an open-arrow icon
  and an X.

Rows in the demo:

| Title | Status line | Progress |
|---|---|---|
| `Polish · Watch Videos` | `Rendering animations` | `5/7 Animations` |
| `Breakdown reel` | `Reading the transcript` | `2/5 Watching` |
| `Idea Scout` | `Scoring 140 videos` | `4/6 Scoring` |
| `Cheat sheet · Tokens` | `Writing the draft` | `3/5 Drafting` |

## Screens and states

1. **Agent list** (frame 6, caption "little buddy"): the four rows above.
2. **Detail view** (frame 7, "it's doing step"): header = the row (title, status, progress) with a
   back chevron and two mini avatars. A checklist: `Read final-cut-transcript.md` (checked),
   `Write style-sheet.md` (checked), `Render 01-hook.mp4` (in progress), `Render 02-problem.mp4`,
   `Render 03-huddle.mp4`, `Build CapCut project`. Below it a `Terminal` panel:
   `$ npx hyperframes render . -o 03-huddle.mp4` / `rendering frame 84/139…`.
3. **Permission request** (frame 8, "needs permission I"): the row expands into a card with a
   lime outline; status text turns lime: `needs permission`. A dim command line (`Bash: npx
   hyperframes render … -o out.mp4`). Buttons: `Allow` (lime), `Deny`, `In VS Code`.
4. **After Allow** (frame 9, "right there and"): the row is back in the list, status `Allowed ✓`.
5. **Question** (frame 10, "it without opening"): expanded card, status `asks a question`, tag
   `HOOK`, text `Which hook should I use?`, options `The pain one` (selected), `The number one`,
   `The question one`. Buttons: `Send` (lime), `Type in VS Code`.
6. **Arrow** (frame 11, "click the arrow"): cursor on a row's arrow icon = jump to that session.
7. **Cross off** (frame 12, "or cross off a"): hovering a row's X shows a red `Close` pill.

## What is the ask vs. illustration

- Ask: the mechanism. A corner widget listing every agent with its step and progress; a detail
  view; answer permission prompts and questions in place; jump to the agent; cross it off.
- Illustration: the demo's agent names, steps and the VS Code targets. In our app the agents are
  Johnny's PMs and their team members, and "jump" opens the agent's Slack thread.
