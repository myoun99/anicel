## What's new in this version

## New

- **Show the row big** — Every row of the layer rail has a "Show the row big" button between its take and its lane twirl. Pressed, the row stands three rows tall, and its cells, its X-sheet column and its rail row grow with it. The buttons stay on the first line, and the colour label's plate stands the whole row, writing the step's name out in full. Hold the button and drag up or down to switch the rows you pass, and the row left when the timeline region is folded stands the row's height too. The conte panel's head rows (conte, camera, transition, S rows) wear the same button: a row made big on one panel is big on the other. It is saved with the project and leaves no undo step.
- **A flag on the ruler's end line** — On the timeline's ruler, the X-sheet's rail and the conte panel's ruler, the end line flies a red flag in the markers' band. Drag the flag and the end line moves exactly as it does when dragged in the frames (shown live, one undo); pressing the flag never moves the playhead.
- **Cut length in the cut button's menu** — The cut button's menu has a "Cut length" row for the active cut. The row gives the cut's length (as seconds+koma when the ruler shows them), and its button opens the same window as "Set N commas" to type the cut length in. Applying it is the same as dragging the ruler's end line, so one undo brings it back. It is in the shortcut list as "Cut length" too, so a key can be set for it.
- **Selecting a range with Shift** — A press with Shift held (or with a pen or a mouse while a finger rests on the glass) selects from where you stand to what you pressed; held into a drag, it sweeps on from there. It works the same on the rail rows of the timeline, the X-sheet, the conte panel and the import window, on a cut's cells, on the conte panel's cut row, S rows, transition row, conte and camera row, and on every lane. In a graph, as in AE's graph editor, Shift widens what is picked to the key you pressed.
- **Angle snap for lines** — With snap on for the shape tool's line, an angle cell (1 to 90 degrees) comes up. The line snaps to multiples of that angle from the level (40 gives 0, 40, 80, 120 degrees and so on, and no snap to the upright). On the line tile this switch is named "Angle snap" rather than "Lock ratio". Every other Shift snap stays at 45 degrees.
- **Cutting, copying and pasting rows** — On the conte panel, with rows selected, the pill's Cut and Copy take the selected rows rather than the frame under them, and Paste puts rows down as it does on the timeline. S rows can be selected, cut, copied and pasted too: a cut takes the S row off its track, and a paste puts it right above the row you stand on, among that track's S rows.
- **O.L length on the conte sheet** — A cut whose O.L runs past its conte has, under its total in the time column, the length with the O.L and its margin added (as the timesheet writes 2+0 (2+12)). The page's and the book's totals still add up the cuts' lengths.

## Improved

- **A finger as Shift** — The lasso of the selection, cut and fill tools reads a finger resting on the glass as Shift too. Before, a finger laid down while a lasso was being drawn made the lasso vanish. The straight line drawn with Shift from the end of the last stroke reads a finger as Shift as well. Brush strokes still follow their switch in the settings (off by default).
- **The view while playing through the camera** — A pan or a zoom taken while playing through the camera view stays for the next playback and the next cut. While playing through the camera, "Fit to View" fits the camera's frame.
- **Wheel click** — On the canvas, the wheel click pans (Pan) by default again. A setting that used the default now pans; a setting mapped to another action keeps it.
- **The solo across cuts** — The active layer's solo no longer ends when you move to another cut: the cut you come to shows the row you stand on soloed, and the cut you left gets its eyes from before the solo back. In a gap, the solo waits for the next cut.
- **The solo, the conte pictures and exports** — Turning the solo on or off no longer makes the conte panel's and the conte sheet's pictures again. They are drawn with the eyes from before the solo. Exports (a film, a conte PDF, images and so on) ignore the solo too, and go out with the eyes the file keeps.
- **Between the conte panel's cut blocks** — A cut block shows its band's ground 1px wide at both its ends and before each of its panels, so neighbouring cuts and panels stand apart (two touching cuts by 2px). No line is drawn: the pictures stand 1px back inside the rounded plate.
- **The line between keys** — On every keyed row (lanes, group headers, the camera row), the line between keys runs only where the value moves. A hold key, a key of the same value, or a key on the very next frame draws no line. The timesheet's CAM column no longer joins the keys where the camera stands still either.
- **The camera in the timesheet's memo** — The memo writes a cut's camera moves on one line and leaves the stops unwritten. A line that would pass the memo's width breaks before an instruction (an instruction is never split), and runs on into the right memo when the left one is full. An O.L is written on the first page of the cut it enters as well as on the last page of the cut it leaves.
- **Writing frame counts** — The camera path's rows (12f) and a sound block window's offset (5f) are written as every length is, with no f, and as seconds+koma when the ruler shows them. A key's own name (13f) stays as it was.
- **Importing as a new cut** — A file imported as a new cut lands where the "New cut" button would make one: at a range selected over an empty track, at the frame of a playhead standing in a gap, and otherwise right of the active cut. Where no new cut can be made, the import window's "New cut" is off.
- **A digital timesheet exported with its ink** — In the export window's cel tab, a single digital timesheet exported with its ink also asks for a folder first, since the ink's folder is laid beside the sheet.
- **Names typed again in TVPaint** — When a layer of a .tvpp types the same name again, the same picture comes in as the same cel, and another picture as the next number the layer does not use yet. No cel is named "1-1" any more.
- **Import notices** — When an import warns about one drawing (a TVPaint picture that would not read, a notice about a .clip layer and so on), it names the drawing by its cut, row and cel and the frames its blocks start on.
- **Saving a file of very many cuts** — While a big file, such as one of 1500 cuts, is saved (the first save after opening and autosaves included), the screen stands still far less. The cuts to save are made a little at a time between the screen's turns, and the check of unchanged drawings is split up too.
- **Opening a file** — A file saved by this version opens much faster: the open reads its directory instead of reading the file once for every drawing. It uses less memory once open, too.
- **The size of a saved file** — When drawings near the front of a file are edited and saved, the save fills the gaps near the front, so the file grows less.
- **Projects with many cuts** — Duplicating cuts is faster, and pressing another cut with the conte row's lanes twirled open no longer slows down with the number of cuts (it stalled at 1500 cuts).
- **A transform box over many rows** — Turning or dragging a transform box opened over many rows sticks less: each row resamples only where its ink is, the rows' results are shown together, and nothing waits for the drawing engine. The memory an open box and a confirmed box held is let go of too.
- **Turning pages while playing** — When playback follows along the timeline, the next page is drawn ahead, so the frame the page turns in is lighter.
- **The first stroke after a zoom** — The first stroke after a zoom or a pan no longer draws the whole screen again, so it is not late.
- **Writes while drawing** — Writing cels down to disk while your hand rests, and the writes made when a saved cel is edited or the undo history is moved out, now run on a worker thread, so the hitches they made during strokes and playback are gone.
- **Scrubbing over an O.L** — Scrubbing back and forth over an O.L no longer opens and closes a canvas-sized screen each time, and draws the O.L frames as one picture, so it is lighter.
- **When the graphics device stops** — With "Save and restart", a project that lost some of its last strokes along with the device is not saved over its file: it is kept aside, you are told so, and the app asks whether to open it once it has started again. A project that lost nothing is saved as before. Once the device has stopped, autosave writes no file, and if the graphics engine cannot be opened again, the app tries again every second for 10 seconds.
- **Debug window** — It shows the newest stroke's record span by span, how many screens were opened and closed in all, the longest frames since the reset, and the graphics memory allocator's blocks (taken, handed out, unused). These are counted with the debug window closed too.
- **French** — A brush is called pinceau everywhere (the built-in brushes are Pinceau plat and Pinceau sec), and the linked cut notice says plan lié like the rest.

## Fixed

- After the shape tool's "Lock ratio" was switched, the first shape was drawn with the setting from before the switch (on looked off, and off looked on).
- Moving several blocks on a synced attach row gave one block's picture away twice and moved nothing. The pictures now move along as a plain row's blocks do.
- On the conte panel, with several blocks selected, dragging the grip of a conte panel or of a row riding it changed only the block grabbed. Now every selected block changes, as on the timeline.
- Moving blocks or sweeping a selection past a row with its lanes or a header graph open reached the row after the one under the hand (timeline and conte panel).
- On the conte panel, a block dragged to another row went one row and no further.
- On the conte panel, a range swept on the transition row, an S row or the cut row stayed when a block of another row was pressed. Now, as on the timeline, pressing any row lets every selection go.
- On the conte panel, sweeping the conte and the row riding it together looked as if only one row were selected.
- On the conte sheet with "Black frame round pictures" off, the lines between picture windows were missing, a pale band showed under a picture or a white line over and under it, and at some zooms the line between two panels disappeared.
- With the transition row's eye shut, an O.L still faded the cuts on the editing canvas.
- SE rows took inbetween marks. Marks now go on blocks that are cels only.
- Editing a transform key at the end of an O.L margin and pressing undo sent the playhead to the end line (so did redo and cut commands).
- Stepping frame by frame in a cut an O.L comes into did not get the next cut's drawing ready ahead.
- Importing a TVPaint (.tvpp) file left 64-pixel holes in the fills of some layers.
- After zooming the timeline in with Alt+wheel, the cells near the end line looked empty for a frame.
- With the shape tool in hand, the edges of the brush's buttons were drawn over the tool settings.
- A cel with a very long name could not be written down to disk and stayed in RAM.
- After a transform box was opened and cancelled, or confirmed, the pictures and masks it made were kept, so memory did not go down even after saving or clearing the history.
