# M9 Studio: a visual form designer for native and web apps

Plan, 2026-12-24. **Stages 0 to 2 are built** (see Stages); the rest
is not. "Measured" marks what was tried against this tree; everything else
is a proposal. "M9 Studio" is a working name.

## The aim

Draw a form, double-click a button, write the handler, press Run. The
same form runs as a native desktop program and as a web page.

The reader to convince already uses Lazarus. Drag and drop will not do
it, because they have that. Three things might:

1. **The compiler checks the form.** In Lazarus, the link between a
   form and its code is resolved when the form is loaded. A handler
   that was renamed or removed outside the IDE shows up as a reading
   error at run time. In M9 it is a compile error with a line number.
2. **The browser is a first-class target**, from the same form and the
   same handlers.
3. **Their existing forms open.** An `.lfm` imports with its layout,
   and the native program uses the LCL's own controls.

## What a user writes

The designer owns two files and the user owns one. The designer never
rewrites the user's handlers. It only appends a new empty one.

| File | Owner | Holds |
|---|---|---|
| `Main.form` | designer | the form as text, one property a line, diffable |
| `MainUi.m9`, `Main.m9` | generated from `Main.form` | control names, building the form, sending events |
| `MainForm.m9` | the user | the form's own state and the handlers |

```
PROCEDURE OkButtonClick (VAR f: Form ; sender: MainUi.Control) RAISES Gui.GuiError =
BEGIN
  f.total := f.total + 1 ;
  Gui.SetText (f.ui.TotalLabel, Fmt.I64Str (f.total))
END OkButtonClick ;
```

The generated half is an ordinary `CASE` that a person can read:

```
CASE c OF
| OkButton : MainForm.OkButtonClick (f, c)
| NameEdit : MainForm.NameEditChange (f, c)
END
```

**Measured.** These modules compile and run without an import cycle.
Four mistakes were each refused, with the line:

| Mistake | The compiler's answer |
|---|---|
| handler misspelled | `unknown procedure: OkClik -- did you mean OkClick?` |
| handler has the wrong parameters | `argument 2 of OkClick: cannot pass B1.Control where I64 is expected` |
| a control's arm deleted | `CASE ... is not total (missing CancelButton)` |
| control added, generated code stale | `CASE ... is not total (missing NewButton)` |

**Why not `Button1.OnClick := ...`, as in Delphi?** Also measured: a
form that holds a button whose handler takes the form is refused as a
type that refers to itself. The `CASE` needs no language change, and it
is what makes the four checks above possible. The cost is that a
handler cannot be swapped at run time by assignment. The program tests
its own state instead.

## Architecture

```
Main.form --> generator --> M9 modules --> m9c --> C
                                                   |-- gcc   --> native: LCL controls
                                                   '-- clang --> WASM: DOM controls
```

- **`Gui`, one M9 module.** Controls, properties and events. A control
  is a number, as in `examples/gui`, so no pointer crosses into C and
  user code needs no `UNSAFE`.
- **Layout is computed in M9**, once, for both targets: `Align`,
  `Anchors`, `BorderSpacing` and `Constraints`, with the LCL's meaning.
  The backends only receive rectangles. That is how a form keeps its
  shape on every target, and layout can be tested without a display.
- **Native backend: the LCL**, behind a small library written in Free
  Pascal with a plain C interface. It brings grids, trees, menus and
  dialogs on Windows, macOS and Linux that Lazarus users already trust.
  Users get it prebuilt; only we need Free Pascal.
- **Web backend: the DOM**, through a small JavaScript file. Controls
  are real HTML elements, so text input, accessibility and the
  clipboard are the browser's.
- **The designer is a local web app** served by M9's `HttpServer`. It
  extends `tools/edit`, which already highlights with the compiler's
  lexer and reports `m9c --check`. The design surface uses the web
  backend, so the form being designed is the real one.

### Events

One queue and one thread. Native code asks for the next event, as
`GuiMean.m9` does; in the browser, the page delivers it. Both end in
the same `Dispatch`.

- **Dialogs do not block.** A web page cannot stop inside `ShowModal`,
  so a dialog answers with an event (`ConfirmClose (result)`) on both
  targets. This is the largest change of habit for a Delphi user.
- **Background work** runs in a `THREAD` and posts an event when done,
  in place of `Synchronize`. Native only at first.
- **A handler's failures are visible.** What it can raise is in its
  heading, and the generated dispatcher must deal with it.

### WebAssembly

**Measured.** The handler program above, with M9's runtime, `Io` and
`Fmt`, was compiled with clang 18 and wasi-libc and run in Node. Output
matched native. Size: 40 KB, 16 KB gzipped. The generated C needed no
change.

`m9rt.c` did, in five areas: starting processes, signals, task
switching, file locks and syslog. It now has a `__wasm__` branch, most
of it in `runtime/m9wasm.h`. A `THREAD`, a `TASK` or an `Exec` fails
with the exception a program already handles, and says why.
`runtime/test/wasm.sh` is the gate.

The browser build needs clang and wasi-libc. Native keeps needing gcc
only, plus the prebuilt LCL library.

## For a Lazarus user, honestly

| | Lazarus | M9 Studio 1.0 |
|---|---|---|
| Designer, Object Inspector, double-click for a handler | yes | yes |
| Native controls | LCL | the same LCL |
| Anchors, Align, tab order, menus, actions | yes | yes |
| Browser app from the same form | separate route (pas2js) | yes |
| Form and code checked against each other | when the form loads | when compiling |
| Bounds and overflow checks | optional | always on |
| Opens `.lfm` | yes | imports it, and lists what it could not map |
| Existing Pascal code | yes | **no**: handlers come in as stubs, the Pascal kept as a comment |
| Data-aware controls | many databases | PostgreSQL and SQLite only |
| Third-party components | very many | **no**: a custom control is an M9 module that draws itself |
| Form inheritance, frames | yes | frames only |
| Integrated debugger | yes | **no** |

The last five rows are why someone would stay with Lazarus. The first
audience is therefore new programs, and small tools that need to move
to the browser, not ports of large applications.

## Controls in 1.0

- **Basic:** Label, Button, Edit, Memo, CheckBox, RadioGroup, ComboBox,
  ListBox, SpinEdit, DatePicker, ProgressBar, Image
- **Containers:** Panel, GroupBox, PageControl, ScrollBox, Splitter
- **Larger:** StringGrid, TreeView, PaintBox, Chart (over `Plot`)
- **Not visible:** MainMenu, PopupMenu, ActionList, Timer, Open and
  Save dialogs
- **Data:** DataSource, DBGrid, DBEdit, DBNavigator

Data controls work directly in native programs. A browser cannot open a
database connection, so there they go through a generated `HttpServer`
service. SQLite needs a new M9 binding; PostgreSQL has `Pg`.

## Stages

Each stage ends in something that runs and a gate in `runtime/test/`.

| | Stage | Done when |
|---|---|---|
| 0 | **One button, everywhere.** `Gui` with Label, Edit and Button on both backends; the runtime's WASM path | `GuiMean` runs from one source on Linux and in Chromium, and both show the same result line |
| 1 | **Forms as files.** `.form` format, generator, layout engine | the generator is byte-stable; the four mistakes above are gated; layout matches rectangles recorded from the LCL |
| 2 | **The designer.** Palette, design surface, Object Inspector, component tree, undo, double-click, Run | a browser test draws a form, writes a handler, runs it and sees the answer; a hand edit of `MainForm.m9` survives byte for byte |
| 3 | **Lazarus import and the full control set** | a set of public `.lfm` files imports, with every unmapped property listed; native also passes on Windows and macOS |
| 4 | **Data.** SQLite, data controls, the web service | one master-detail program runs native and in the browser |
| 5 | **Release.** Packages, a tutorial chapter, "M9 for Lazarus users" | someone who uses Lazarus builds the tutorial program without help |

**Stage 0 is done** (2026-12-24, Linux only), in the M9 Studio
repository. `GuiMean` and a second program of hard cases take the same
mouse and keyboard steps in a GTK window and in Chromium, and print the
same bytes. Both unknowns held: the LCL works behind a C interface, and
DOM events reach M9 handlers. What it taught:

- **`Run` cannot return in a page.** The end of a module body frees the
  storage its handlers still read. So `Run` unwinds out of the program
  and leaves its frame alive.
- **A handler that fails costs one event, not the program**, on both
  sides. The failure is reported by name.
- **Size.** `GuiMean` is 126 KB of WebAssembly. On the desktop the LCL
  library is 4 MB beside the program.

**Stage 1 is done** (2026-12-24, Linux only). `examples/Mean.form`
there becomes a program on both targets. The gate resizes it twice
while clicking and compares the output. What it taught:

- **The layout is the LCL's, to the pixel**, for what stage 1 covers.
  A small Pascal program recorded where the LCL puts every control of
  399 random forms at five sizes: 7,640 places, all equal. Two rules
  would have been guessed wrong. Of two controls at one place, the
  later one goes first; and a control too wide for a parent aligned
  Right hangs out on the left, which is a slip in the LCL.
- **The LCL has no answer for some forms.** On one of the 400 it raised
  a layout loop error. M9's version stops after a fixed number of tries.
- **Not covered yet:** `AutoSize`, `AnchorSide`, `ChildSizing`, and
  `Anchors` on an aligned control. The `.lfm` import of stage 3 meets
  all four.

**Stage 2 is done** (2026-12-24, Linux and Chromium only). The gate draws
a form with the mouse, writes a handler with a mistake in it, goes to
the line m9c names, mends it, and runs the form in the browser and on
the desktop. What it taught:

- **An edit is a function of the text.** The page sends the form's text
  and one edit, and gets the new text and every rectangle. The designer
  keeps no state, undo is a list of texts, and all of it is tested
  without a browser.
- **The form being designed is the real one.** Its controls are made by
  the function and the style sheet the program's page uses. The gate
  compares place, size and font with the running page: equal.
- **Byte for byte needed care in the page.** A browser's text field drops
  the line ends of Windows. The designer puts them back.
- **Left out:** choosing several controls at once, and more than one form
  in a program.

**Stage 3 is done** (2026-12-24). 32 kinds of
control work on both sides. All 885 `.lfm` files of Lazarus 3.0 import:
of their 131,978 properties 71% are brought over, 12% say nothing here,
and 18% are lost, each listed with the reason. Programs for Windows are
built on Linux, and pass under Wine and on Windows Server 2025 with every
step of the test, dialogs included.
On macOS 15 (Apple silicon) the form with one of every control builds
with the LCL's Cocoa interface, reads back every property as on Linux,
and hears its timer, a click and typing. The longer list of mouse and
keyboard steps, the dialogs and the designer have not been tried there.
What it taught:

- **A second reader is worth its price.** The report is held to the file
  by a parser in another language that shares no code with the importer.
- **`m9c --check` looks at one module.** A program that checks says
  nothing about the modules it imports; each has to be checked itself.
- **Free Pascal 3.2.2 loses registers on Windows.** It saves 16 bytes of
  `xmm6` and up and sets 8 aside. A string in the caller vanished. Calls
  into the library now go through a layer in C that keeps them.
- **On macOS a timer does not end the wait for an event.** The LCL's own
  programs do not notice, because a handler runs inside the wait. Here an
  event is queued, so the queue now wakes the wait itself.
- **Answers that come late find faults.** The designer's test now delays
  every answer, and so found an edit that was lost.

**Programs of several forms** (2026-12-24) came after the stages. A
`.project` file names the forms, `Show`, `ShowModal` and `ModalResult`
work as in Lazarus, except that `ShowModal` does not wait and the answer
comes in `OnReturn`, and the designer edits the forms of a project side
by side. The same steps print the same lines on Linux, in Chromium and
under Wine. Windows itself and macOS have not been tried with it.

Next is an IDE for M9 made with the Studio: its plan is
`docs/ide-plan.md` in `m9studio`. Its first stage is built: an editor
that checks, builds and runs, and that has rebuilt itself. In a page its
code editor is `tools/edit/cell.js` from here, which a page can now give
the colours and the findings itself. `m9studio` keeps a copy, and its
gate compares the two.

## Risks

- **Size.** About 30 controls on two backends is most of the work. A
  control enters the palette only when it works on both.
- **Two renderings.** Fonts differ between targets, so text can be
  clipped on one. The designer offers both previews and warns when a
  caption does not fit.
- **WASM in the runtime** adds a fourth platform to every gate round.
- **The designer runs the user's code** on the user's machine, as
  `m9edit` does: it listens on loopback only, and needs a per-session
  token so that other web pages cannot drive it.

## Decisions

The author agreed to all three recommendations on 2026-12-24: the LCL,
WASM, and a repository of its own.

1. **Native controls: the LCL (recommended) or libui-ng?** The LCL is
   what convinces Lazarus users, but brings Free Pascal back as a tool
   for maintainers. libui-ng is C only, and has fewer controls.
2. **Browser programs: WASM (recommended) or handlers on a server?**
   WASM works offline and scales as files. A server is less work now
   but needs a connection for every click.
3. **Where it lives:** a repository of its own (recommended), with only
   the WASM runtime path in this one. This repository is mirrored from
   the development tree, so that change must land there.
