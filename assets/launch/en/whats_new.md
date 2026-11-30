## What's new in this version

## New

- **Handles that are easier to grab** — The transform box's corners and grid points, a path's handles, the lane graph's key handles, the pressure curve's points and a guide's handles are small at rest, and grow to the area that grabs them (16px) while the pointer is over them or holds them.
- **Numbered runs named in the import window** — A row that gathers a numbered run shows the run's span in its name, such as "B1–B5", instead of in the option cell.
- **When the app dies while saving** — If the app dies during Save As, the next launch asks whether to open the file it left in a new tab. That tab has no place to save to yet, so its next save starts with the save window.
- **A colour label cell in the import window** — Each row that will make a layer has its colour label set before it comes in. It starts from the stage in the folder's name and the correction letters in the picture's name (a1s → animation director, and so on), upper or lower case alike. A correction whose stage is unknown comes in as LO animation director, a picture that is no cel such as _BG as Art LO, and one no rule speaks for comes in with no label.
- **Picking rows in the import window** — Rows are picked the way the layer rail picks its own. Drag to pick several rows, change a cell on all the picked rows at once, and drag across an on/off cell to switch many rows as layer visibility does. The preview shows the one row stood on, and "Select all" sits in the header's empty slot.
- **Opening files on iPad and Mac** — Tapping a .anicel file in the iPad's Files app or the Mac's Finder opens that file.
- **The Art colour label** — Art is back among the colour labels. Its material is written "Art LO", and its corrections are LO's. An image layer is made as Art LO. The timesheet reads a picture row by its colour label, not by its layer kind, so a row labelled Art is a BOOK. With one picture it is marked as a BOOK; with two or more, its timing is written in a column of the ACTION area but counted as no stage (nor in the cut envelope's count). An image layer with no label, or with the label of a stage that counts such as LO or Key, is written as a cel, as an animation layer is. The export window's cel tab has an "Art" kind: with the filter on LO or Rough Key, Art LO goes out; on a correction such as the animation director's, that correction's Art goes out whatever the stage; on Key's material and the stages after it, none does.
- **Cut and Delete on a synced attach row** — On a synced attach row, standing on a block that holds a picture lights Cut and Delete. Pressing one keeps the block and empties its picture (one undo brings it back). With a band, every synced attach row block the band touches is emptied, and a picture that was cut goes in by the law of the row it is pasted on. Deleting while standing on a synced attach row over the conte in the conte panel does the same.

## Improved

- **Opening the transform box** — Tiles the selection covers whole are lifted as they are, with no pixel work, so opening it across many frames no longer waits for the GPU. The first stretch after it opens no longer waits for the lift either.
- **While rotating or scaling** — The transform preview no longer waits for the GPU.
- **The wait window at launch** — The wait window stays until the drawing engine has compiled everything. The slow stretch after it went away is gone; in exchange, a first launch that has to compile shows the wait window a little longer.
- **The canvas at 50–100%** — At these zooms the canvas samples bilinearly, which draws the screen more lightly.
- **Effect plug-ins** — A plug-in run no longer holds the drawing engine, so other drawing does not wait behind it. Run again on the same frame, it redraws only what the changed places reach, and the steps the plug-in overwrites are not made.
- **Cel memory** — A tile with a stroke record keeps no separate RAM copy, so drawn cels use less memory. Pastes, moves, confirmed transforms, fills, erased selections, blurs, colour edits (Replace colour, Clear pixels, Binarize, Delete colour, Keep colour), effect plug-in results, and pictures made from text, cel number tags and .clip vector layers now do the same, and are no longer copied into RAM when you pause. The pictures stay as they are.
- **Deleting a colour across many blocks** — The cel work done ahead no longer stops the screen waiting for the GPU.
- **When playback runs short of memory** — If a cut does not fit in the playback room, pictures outside the stretch that fits from the playhead on (such as the part already played) are let go ahead of time to make room for the ones coming up.
- **Moving the pointer** — Less is redrawn when the pointer moves over scrollbars, the dock, colour swatches, the palette, a timeline lane's key buttons and the brush list's cells.
- **Rasterizing a reference that stands still** — Rasterizing a row moved by a reference effect (such as the paper) bakes the picture where it stands, with no transform key, when it does not move. A row that moves keeps its transform keys as before.
- **Playback warming** — Compositing a picture writes the result straight into its place from the last pass and takes its new places in one go, so each picture is made faster.
- **When the drawing engine stalls** — If the drawing engine makes no progress for more than 30 seconds, the app no longer stays frozen: it opens the graphics engine again and says it restarted.
- **The cel tab's final output list** — It shows only the files that will really be written, so the attach arrows are gone.
- **Debug window** — The input inspector shows the raw input the OS handed the window, beside what the app heard.
- **Moving to another layer** — A move that changes what the canvas shows, such as moving to another layer while the active layer is soloed, waits until the picture of the layer it goes to is ready, and then the layer, its eyes and the screen move together — the same rule the playhead follows when it waits for the next picture.
- **Opening a folder** — A folder is imported exactly as if the files inside it were picked together.
- **Previews of a still picture** — In the import window, the viewer and the export window, a preview of a single picture leaves the playbar under it empty. Its place stays, so the picture does not move when a movie is picked.
- **Previewing a numbered run in the import window** — A picture of the run outside IN/OUT has its name shown in the colour of what is off, as a picture that does not come in. The playhead stays where it is, as in the export window's preview.
- **Names and base in the export window's cel tab** — The cel tab's rows and files are called by the stack's base (cel 3 of A's free attach is A3, not A+33). Press the "Base" slot to pick the layer that numbers the cels; with the base turned off, the topmost free attach layer numbers them.
- **Holding a shortcut** — On iPad too, a shortcut held down — flip, brush size, undo and the like — keeps repeating. The repeat rate follows each OS's keyboard setting; on iPad it is 30 times a second after 0.5 seconds.
- **VRAM tidied while you pause** — While you pause, the gaps in the cel tiles are gathered and the emptied pages given back, so less VRAM is used after erasing or moving a picture.
- **Dragging the end line** — Drag the end line to the edge of the view and the timeline, the X-sheet and the conte scroll along.
- **Dragging a large transform box** — While a large transform box across many frames is dragged, only one redraw runs at a time and the ones already passed are skipped: fewer stalls, and less memory.
- **Pressing an eye during a solo** — While a layer is soloed, pressing a row's eye, or Show all / Hide all in the eye column's header, ends the solo. The rows shown at that moment stay as they are and only what you pressed changes; one undo brings back the eyes from before the solo. The camera's eye leaves the solo up.
- **Dragging a block to trade pictures** — On a row where dragging a block trades pictures, such as a synced attach row, the held block's picture trades with the block under your hand. Holding a block by its tail and crossing a single frame trades with the next block, and a hand over a frame with no block trades nothing. After the trade, the selection stands on the blocks that took the pictures. The timeline, the timesheet and the conte panel do the same.
- **Exporting several files** — On iPad too, several files ask for a folder first and are written there (one file still goes through the OS's save window). The iPad's and Android's folder windows cannot reach Google Drive, so the line beside the Export button adds "Google Drive cannot be chosen". On Mac, a single file is written straight where the save window answered.

## Fixed

- Exported sound left out a layer's filters, such as its equalizer.
- The import window asked whether to match a movie's frame rate even when that movie was unchecked and not coming in.
- On Android, the app restarted when a keyboard came back from sleep, or when the HDR screen, DeX or bold text setting changed.
- On Android, the app died when the save or open picker covered it, or when going Home during playback.
- In the export window's cel tab, the paper was laid without the transform effect even with layer effects on. Rows now sit where the movie and image tabs put them.
- While a selection was moved or transformed, its marching ants moved apart from the picture on the screen, and a selection confirmed at a fractional position landed one pixel off its picture. The ants and the selection now follow where the picture is drawn.
- On Android, iPad and Mac, cancelling the folder picker showed a notice that Google Drive cannot hand over a folder. Cancelling now shows nothing.
- In windows with several buttons side by side, such as the movie frame rate window, long button words (in Japanese and other languages) broke onto two or three lines. The window now widens until each button's words fit on one line, as far as the screen allows.
- Scrolling the timeline fast vertically drew a row's pictures (cel bars, dialogue, waveform pills) a row behind their labels, or left them out, for a frame or two. Even in a frame whose picture is not ready yet, a block's place and its grips are drawn in the same frame as the labels.
- Dragging a key handle on a lane graph (the speed graph and others) shrank it back on the drag's first step. It now stays large while held.
- Hovering the mouse over the buttons on a timeline layer row, such as the eye and the lock, showed no hover. Outlined buttons such as the blend mode chip now show their hover too.
- On Android, such as a Galaxy Tab, Japanese (kana) typed into the Text tool from a hardware keyboard came out in Latin letters. The tool now uses the device's input method as it is, as the other text fields do.
- At 90% display scale, scrolling the timeline fast vertically drew the block corner grips of a row that had just come in faintly for a frame or two.
- On Android, such as a Galaxy Tab, importing pictures named by number alone (0001, 0002) from Google Drive gave the layer a name other than the picture's. The layer now takes the name of the picture you picked.
- Each save grew the file by what the save before it had left behind.
- In a dock at rest, the end rows of the layer bar's vertical scrollbar thumb showed in a different colour than while it moves (at a fractional UI scale such as 0.9).
- On iPad, a cel export did not replace a file of the same name but left another copy beside it. A file of the same name is now replaced.
- On Android, such as a Galaxy Tab, a single picture exported as PNG landed under a name such as "1.png (1)". The name told after a single-file export is now the name it really landed under.
- While zooming, turning or flipping, the canvas pill's zoom and rotation and the scrollbars moved ahead while the canvas picture had not changed yet. They now follow where the canvas picture really stands.
- Reinstalling an effect plug-in under the same name, or removing one, left the old one in the list although its files had been replaced or deleted.
- A long sound is read in stretches around where it plays, and a stretch once read was never used, so the sound did not play.
- Importing a cut folder whose BG or BOOK has several versions listed the latest version among its own older ones.
