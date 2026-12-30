## What's new in this version

## Changed thanks to your feedback

We heard that you would like the on-screen scroll bars gone, and made a setting that hides them.

- **You can hide the canvas's scroll bars** — Turn off "Canvas scroll bars" at the bottom of "Preferences" › "Display". The scroll bars go from the canvas you draw on, and you can draw where they were. Those of the viewer, the timesheet, the conte sheet, the timeline and the conte stay.
  ![On](scrollbars-shown.png)
  ![Off](scrollbars-hidden.png)

We heard that every panel should have a minimize button of its own, and gave the panels one that folds them.

- **Fold panels to a single line** — The panels on the left and right now have the timeline's "Collapse" button on their tab row too. Press it and only the tabs stay; press a tab on the folded line to open the panels again. What you fold stays folded the next time you start the app.
  ![Open](panel-open.png)
  ![The upper panel folded](panel-folded.png)

We heard that the pressure curve belongs with the brush's settings and was hard to set, and changed where it is and how it looks.

- **Set the pressure curve in "Tool settings"** — Its button used to stand beside the size and opacity bars. It is now at the end of the "Size" and "Opacity" rows in "Tool settings". What is off is dimmed, and can be adjusted once you turn it on. "Blend mode" can be chosen in "Tool settings" too. If a brush does not show it, turn on its eye in "Brush Details".
  ![The button at the end of the "Size" row, pressed](pressure-curve.png)

We heard that you would like the brush's size bar in other places too, and made it stand where you put it.

- **Put the brush bar where you want it** — It used to stand only at the middle of the canvas's left side or on the top strip. Now drag it by the dots at its end to anywhere along the four sides of the canvas, or to a free spot on the top strip. Near the middle of a side it snaps to the middle. To hide it, turn off "Brush bar" in "Settings" › "Panels".

We heard that strokes look shaky even with the stabilizer off, and changed how the pen's position is read.

- **The pen's position is read more finely (Windows)** — It used to be read in whole screen pixels. Now it is read finer than a pixel, as the tablet reports it.

We heard that the line trails the pen a little, and made a new way for it to reach the screen.

- **The line stays closer to the pen (Windows)** — The line you are drawing now goes straight to the screen instead of by way of the app's window. The first stroke you draw after stepping to another frame also shows on the screen sooner.

We heard that it was a bother that the buttons under a selection showed only with the "Select" tool, and made them stay for as long as something is selected.

- **The buttons under a selection stay with every tool** — They used to show only with the "Select" tool. Now they stay when you change to the brush or the eraser, so you can deselect or invert the selection without changing tools again. With the "Transform" tool, its own buttons take their place.
  ![After changing to the brush](selection-pill.png)

## New

- **Glow** — Makes the bright parts of a picture shine and spread into what is around them. Add "Glow" from the "Effects" menu › "Video" › "Stylize". Set how bright a part has to be to shine ("Glow Threshold"), how far it spreads ("Glow Radius") and how strong it is ("Glow Intensity"), or tint it in two colors with "A & B Colors". When you export with the AE script, its values go into After Effects' Glow as they are. How it spreads may look a little different there.
  ![Before](glow-before.png)
  ![With "Glow"](glow.png)
- **About 70 new effects** — "Minimax", "Simple Choker" and "Matte Choker" thicken or thin lines; "Linear Wipe", "Radial Wipe", "Iris Wipe", "Gradient Wipe" and "Venetian Blinds" wipe a picture away or in, little by little; and "Drop Shadow", "Radial Shadow", "Mosaic", "Emboss" and "Noise" are here too. "Sharpen" and "Unsharp Mask" make a picture crisper, and "Channel Blur", "Compound Blur" and "Median" soften it. "Gradient Ramp", "4-Color Gradient", "Checkerboard", "Grid" and "Circle" draw patterns, "Luma Key" keys by brightness, and "Unmult" lifts a picture off black or white. Correct colors with "Levels", "Exposure", "Color Balance", "Tritone", "Invert", "Black & White" and more, and bend the picture with "Corner Pin", "Bulge", "Ripple", "Wave Warp", "Polar Coordinates", "Optics Compensation", "Displacement Map" and more. "Fractal Noise" makes cloud-like patterns, "Turbulent Displace" stirs the picture along such a pattern, and "Roughen Edges" roughens its edges. "Beam" and "Ellipse" draw a beam of light and a ring, "Selective Color" corrects each family of colors on its own, "Solid Composite" lays one color behind the picture, and "Transform" moves, turns and skews it. The waves of "Ripple" and "Wave Warp" move without any keys. They are in the "Effects" menu › "Video", by category. When you export with the AE script, their values go as they are into the nearest After Effects effect. The app draws them its own way, so they may look a little different there.
  ![Before](effect-none.png)
  ![Minimax](effect-minimax.png)
  ![Drop Shadow](effect-drop-shadow.png)
  ![Wave Warp](effect-wave-warp.png)
  ![Mosaic](effect-mosaic.png)
  ![Venetian Blinds](effect-venetian-blinds.png)
- **Folders come in as bundles** — Each folder you open stands in the import window as one bundle, and the pictures, sounds and timesheets in it go into the cut whose number is in the folder's name. If there is no such cut, one is made at the size of the cels. For each bundle you can correct the cut number, or send it to a folder in the current cut, a new project or the media pool instead. You can also make an "Empty bundle" and drag rows into it. On Windows, macOS and Linux you can open several folders at once.
  ![Two cut folders, opened](import-bundles.png)
- **The camera's moves are written on the canvas** — Between every two keys you now read "PAN", "T.U" and the like, along the path the top left corner of the camera takes, the corner a key's name stands at. An arrowhead stands wherever the path reaches a key, so you can see which way it goes. Pictures you export with the camera work show the same.
  ![A camera going right](camera-path.png)
- **"Burn-In" prints the cut's name and the time over the picture** — Open the "Cut" row in the Conte panel and "Burn-In" is at the bottom. Turn on its fx and three lines appear at the top right of the picture: the cut's name with its conte panel's number, the time in the cut, and the time in the whole film. They are in playback and in video export too. On the canvas you can drag all three together, change their size, "Text Colour" and "Box Colour", and set keys.
  ![The three lines at the top right](burn-in.png)
- **Send what you export straight to another app (iPhone, iPad, Android)** — When an export is done, press "Share" beside "Export" to hand the movie or the pictures to another app. Several pictures all go together.
- **FX plugins can draw with floats** — Until now a plugin could only work in integers. Now it can use floats and still draw the same picture on every device. A plugin that does little but floats is slower for it. This is for plugins made with the new SDK.

## Faster

- **Drawing on a layer with a blur is lighter** — Each move of the brush used to blur the layer's whole picture again. Now only the part the brush touches is blurred again. On a rotated layer, too, only the part the brush touches is drawn again.
- **Drawing in a cut with many rows takes less work** — Every move of the brush used to look through all the rows of the cut several times over. Now the rows that have not changed are checked together, once.
- **The line lags less with the brush-shaped cursor on (Windows)** — The cursor's outline used to be drawn along with the app's screen, so the line fell further behind the pen while other programs kept the machine busy. Now the outline moves on its own. This is for when "Cursor" is set to "Brush" in "Preferences" › "Display".
- **Blurs are faster** — On a picture drawn on only part of the frame, "Gaussian Blur" and "Directional Blur" are drawn about two to three times as fast. "Directional Blur" is that much faster on a picture that fills the frame, too.
- **Moving between cuts stalls less in works with a great many cuts** — The later in the work a cut stood, the longer the screen used to stall as you moved to it (Surface Pro 11, late in a work of 1,500 cuts: 0.11 to 0.16 s). Now the last cuts come up as promptly as the first.
- **Adding or deleting a layer stalls less in works with a great many cuts** — The stalls when you did so, or undid it, are down from 0.05 to 0.14 s to 0.01 to 0.04 s.
- **The timeline stutters less as you scroll it sideways** — In a cut with many rows and frames, scrolling the timeline sideways used to be jerky. Less is now worked out again at each step, so it moves more smoothly than before.
- **The Conte panel is lighter in works with many cuts** — With a great many cuts, the screen used to stall for a moment when you deleted cuts, undid that or zoomed. Now only the panels in sight are prepared, so it stalls less. The picture also stops less while the conte of a very long work plays.
- **Dragging the end of a panel or a cut in the Conte panel follows your hand more smoothly**
- **Numbered pictures import faster** — Each file used to be read twice. Now it is read once, and TGA files are decoded faster (Surface Pro 11, 83 TGA files of 15 MB each: 7 s to 2 s). PNG files come in about 1.2 to 1.8 times as fast, too.
- **PSDs with many layers come in faster, on half the memory or less** — When a PSD was opened out into layers, every layer used to be unpacked at once and then cut one by one. Now layers are unpacked only as they are needed, and several are cut side by side. Exporting a PSD takes less memory too.
- **The screen stutters less while a large .clip opens** — While a .clip with 194 vector layers opened over 17 seconds, the screen used to stand still for about 4 seconds in all. Now it is 0.2 to 0.4 seconds (Surface Pro 11). Opening takes as long as before.
- **The export window stalls the screen less** — The short stalls when you first opened the export window after starting the app, and when you pressed "Image", are shorter. The short freezes during an export while other programs keep the machine busy are reduced too.
- **Movies export faster** — The export is about a tenth faster (Surface Pro 11), and the screen stutters less while it runs.
- **Numbered PNGs export faster** — Several of a run are processed at once (Surface Pro 11, 24 pictures of 1920×1080 with large files: 5 to 6 s down to 1.2 to 1.6 s).

## Brush response

The smaller the number, the closer the line follows your pen. (1.0.1 → 1.0.2)

**Surface Pro 11 (Windows · ○Hz)**

- Blank paper: ○ → ○ms
- A layer with a blur: ○ → ○ms
- A cut with many layers: ○ → ○ms

**Windows desktop (○Hz)**

- Blank paper: ○ → ○ms
- A layer with a blur: ○ → ○ms
- A cut with many layers: ○ → ○ms

**Galaxy Tab ○ (Android · ○Hz)**

- Blank paper: ○ → ○ms
- A layer with a blur: ○ → ○ms
- A cut with many layers: ○ → ○ms

**iPad ○ (○Hz)**

- Blank paper: ○ → ○ms
- A layer with a blur: ○ → ○ms
- A cut with many layers: ○ → ○ms

**Mac ○ (○Hz)**

- Blank paper: ○ → ○ms
- A layer with a blur: ○ → ○ms
- A cut with many layers: ○ → ○ms

On every device, the same line was drawn automatically and timed.

## Improved

- **"Change Color" and "Change to Color" pick the colors that look alike** — Choosing the red of a coat could change the skin as well, and turning a color changed how bright it was. Now the colors that look alike are picked together, and turning a color keeps its brightness. The same values pick a different range, so please look over "Matching Tolerance" and "Hue Tolerance" in projects made in an earlier version. "Tint" comes out a little darker in reds and blues and a little lighter in greens, and "Mask Feather" of a "Mask" spreads a little less. Where a "Track matte" is set to "Cut by luminance", reds and blues let a little less through, and greens a little more.
- **Pictures the timesheet does not name are pointed out** — When you bring in a timesheet, a picture with no cel on it is placed on no frame. It used to happen without a word. Now you are told how many there are and on which layer. The pictures stay in their layers.
- **A window's number is edited in its own box** — Pressing a number box used to open the number pad. Now you type in it, select by dragging and delete, as in any text box. The pencil at the right of the box opens the pad. Tab takes you to the next number. The canvas and camera sizes, a new cut, the frame rate, a sound's "Offset" and the rest all work the same way.
- **The camera's "Scale" is the size of its frame** — The number used to grow as you made the frame smaller. Now a smaller frame has a smaller number, as with the transform of any other layer. Files you made before open looking just as they did.
- **A camera move that goes on is written once** — When the same move goes on through a key, the fixed text of the timesheet's memo column and of the conte sheet writes it as one, "A~C T.U". With no key between, it is "A-B T.U" as before. A pan that goes and comes back, and a rotation that turns the other way, are written as two.
- **Quick presses in a row all count** — On a slow screen, pressing + and − or the page buttons quickly could lose a few of the presses. Now each one counts.
- **"Fill Beyond Canvas" fills what nothing closes, too** — An area that nothing closed outside the canvas used to be refused with a notice. Now it is filled up to the pasteboard's edge.
- **You are told what a paste had no place for** — When you copy several rows and paste them low down, or paste keys of a row this cut does not have, whatever has nowhere to go is left out. It used to happen without a word. Now you are told how many were not pasted.
- **"Convert to linked cut" shows everything it changes** — It used to list only the drawings and effects that would change. Now the layer settings, such as blend mode and opacity, and the keys are listed in the window too, before you convert.
- **You can save even when a picture cannot be read** — A single damaged or unreadable picture used to stop the whole save. Now you are told which picture it is, and choose whether to read it again, save without it, or cancel. A picture left out is tried again at the next save. Autosave leaves it out and tells you afterwards.
- **You are told when a drawing's data has changed since it was saved** — A failing disk or a copy that went wrong can alter a drawing inside the project file. It used to be shown altered, with nothing said. Now the canvas says "Altered drawing"; press it to keep the drawing as it is, restore it from history or reset it.
- **Select a range on the conte panel's "ACTION" row** — Delete, copy or cut the words of several cells at once, and paste them on others. Drag the words you selected to swap them with those of other cells. The cells' pictures and lengths stay as they are.
- **Tap a cut number or a time on the conte sheet to go to that cut** — You used to have to tap its picture.
- **Drawings of rows that are off are listed too** — In the export window's "Cels · Timesheet" tab, a row that was off showed its drawings only once you had turned it on. They are now there from the start, turned off, so you can see what a row holds before turning it on, or turn on a single drawing.
- **Drag a panel by its button** — You used to have to catch the thin band above the button. Now drag a button on a side strip, or a panel's tab, just as it is. Let go inside the button and it is pressed, as before.
- **Projects open with the whole canvas fitted to the screen** — The paper used to open at its real size in the top left corner of the canvas, so only one side of a large one was in sight. Now it opens as though you had pressed "Fit to View". Until you first press on the canvas, it is fitted again as you resize the window or open and close panels; after that, the view stays where you left it.
- **Groups of buttons stand apart** — Only thin lines used to part the buttons on the left, right and top strips. Now each group sits on a pill-shaped ground of its own.
  ![Before](strips-before.png)
  ![Now](strips.png)
- **The strips lose their ground, and the buttons float over the canvas** — Strips used to take up the left, right and top of the window. Now only the groups of buttons stay over the canvas, so the canvas runs to the window's edges, and you can draw in the gaps between the groups. If you prefer the strips, turn on "Toolbar background" in "Preferences" › "Display".
  ![As it starts](strips-alone.png)
  ![With "Toolbar background" on](strips-ground.png)
- **Buttons that are on stand out** — Only the icon's color used to change. On the left, right and top strips, a button that is on is now a circle filled with the accent color.
- **A flatter, cleaner look without outlines** — The lines around the groups of buttons on the canvas, around the bottom panel and around the color circles are gone.
- **Bars with only a few values are simpler** — Bars with few values to choose from, such as "Expand" and "Gap Close" of "Fill", no longer have the ＋ － buttons and the pencil. Drag the bar or turn the mouse wheel.
- **The New Layer button asks which kind** — Pressing it used to make an animation layer at once, and the other kinds were behind the arrow beside it. It now opens a list of the layers you can add, and the arrow is gone. The shortcut still makes one at once.
  ![The list it opens](add-layer.png)
- **The playback buttons stand down the left of the panel** — They used to share the top row of the timeline and the Conte panel, and on a narrow screen only a few of the other buttons were in view. They are now at the left edge, and the top row shows more of the others. The playback speed and "Show X-sheet" are on the tab row at the bottom, to the left of "Collapse".
  ![The left end of the timeline](playback-buttons.png)
- **Scribble writes only in the box you are typing in (iPad)** — It used to look for handwriting each time Apple Pencil touched the canvas or a button too. Now tap a box to open it, then write in it by hand.
- **Fast lines are joined with curves** — When the pen moves very fast, the places it is read at lie far apart, and a line could look angular. They are now joined with curves, as in CLIP STUDIO PAINT. This is on from the start, and "Curve fast strokes" in "Preferences" › "Input" turns it off.
- **The tablet's signals can be read directly (Windows, experimental)** — Turn on "Read the tablet's signals directly" in "Preferences" › "Input", and the signals are read before the tablet's driver evens them out, so the line can follow the pen sooner. When first turned on, some fifteen strokes go as before while the app works out how to read the tablet, and nothing changes on a tablet it cannot read. Turn it off if the line strays or the pressure is wrong. It is off to begin with.
- **Brush tips made from large pictures stay sharp** — A picture brought in as a "Brush Tip" used to be reduced to 256 pixels on its longer side, and looked blurred when stamped with a large brush. Now it is not reduced up to 1024 pixels. Pictures and brushes you brought in before become sharp when you bring them in again.
- **Textures of imported brushes are drawn at their own size** — The texture picture of a brush imported from CLIP STUDIO PAINT or Photoshop used to be laid reduced to 256 pixels, so its pattern came out small, and one that was not square left empty bands. It is now laid at its own size, with no bands. Please import brushes you brought in before once more.
- **Imported CLIP STUDIO PAINT brushes draw closer to their original line** — Brushes whose gap was set to wide, normal or narrow used to come in with a different gap, spray brushes stamped one large shape instead of small dots, and a tilted brush tip leaned the other way. Gap, spray, angle, density, paper texture and the start and end of a line are now read the way CLIP STUDIO PAINT uses them. Brushes you imported before stay as they are. To use them as they are read now, import them once more.
- **Saving very large drawings takes far less memory** — With a very large drawing, such as one filled beyond the edges of the paper, saving the project used to take several times the drawing's own size in extra memory. On a tablet with little memory, the app could close at that moment. Opening such a project takes a little less memory too.
- **Closing asks with three buttons: "Save", "Don't save" and "Cancel"** — "Save as" used to stand among them, and it was not clear at a glance which button closed without saving.
- **PSDs numbered in a row come in as the frames of one layer** — PSDs grouped by number, such as A1, A2 and A3, used to come in only with each one opened out into its layers. Now choose "Merge layers" under "Options" in the import window, and they come in as frames 1, 2 and 3 of one layer.
- **Left open and idle, the app no longer keeps your Mac awake** — The app used to hold the sound device all the time, so a Mac did not go to sleep by itself while the app was merely open. Now it lets go after five minutes without your touch, and takes it again when you come back. It does not let go while sound is playing.
- **The app now needs a newer operating system** — from this version on it runs on macOS 15, iOS and iPadOS 17, and Android 13 or later. Devices below that cannot get the new version, but the app already installed on them keeps working.

## Fixed

- A drawing you move or copy while a save is running is no longer lost. If that save was writing the whole file anew, the drawing could be lost, and no save after it went through.
- A stroke drawn right after you move to another frame or cut is no longer left out of a save. If you saved before the screen had caught up, the stroke could be missing from the file, with nothing said.
- Drawing quickly right after moving to another frame no longer cuts a stroke short.
- A stroke drawn the moment you step to the next frame no longer disappears. It is drawn on the new frame from its first point.
- Right after stepping to another frame, a stroke, an undo and another stroke made in quick succession now happen in the order you made them. The undo could be lost, and the first stroke stayed. A stroke drawn while an undo was taking you to another frame could also vanish. It now stays, on the frame you were taken to.
- In a heavy cut, pressing play the moment you step to the next frame now plays from the frame you stepped to. It sometimes played from the frame before it.
- On a layer's row, the timesheet cell and the fold button now respond right up to their top and bottom edges. Pressing near an edge used to select the row instead.
- On a phone held upright, a project can now be closed when two or more are open. Each line of the project list has its own close button.
- The screen no longer catches when you import a merged PSD. A PSD with pictures hidden by a mask also makes a smaller project file than before.
- Opening a PSD with many layers out into layers no longer makes the screen stand still for a moment.
- When a project's file has gone missing and saving on the way out fails, the window stays open. It used to close even though nothing had been saved.
- On a Mac, clicking the red close button with unsaved work now asks whether to save first. Before, the window vanished without asking, and the app stayed in the Dock, where clicking its icon did not bring the window back.
- On a Mac, the first window now opens larger, and ⌘M (minimize) and ⌃⌘F (full screen) work. The first window used to be too small for the settings of the export window.
- Closing the app or a project's tab in the middle of a stroke, or with text you have not confirmed yet, now asks whether to save first. Before, if nothing else was unsaved, it closed without asking and that stroke or text could be lost.
- In a project kept in a synced folder, the screen no longer stops for two to five seconds as you draw or flip through frames. It could as a save began, and a little after one, while the sync app was reading the project file.
- Changing a setting, a brush or a panel no longer waits for the disk. On a slow disk, the screen could stop for a moment.
- When autosave is due in a project you have never saved, "Never saved" now appears at the bottom of the canvas instead of a window. Tap it to choose where to save. The window used to come up while you were drawing, and the next stroke was not drawn.
- A picture copied from another project and pasted now stays as it is after you close that project. Once you had closed it and looked through many other pictures, the pasted one could look empty or fail to save.
- Pictures of different sizes brought in with a timesheet now all go into their own cels on it. Only those of the first size did, and the rest stood on rows of their own.
- Once a file that had gone missing is back, "Refresh from file" takes it off the media files not found. It used to stay listed there until you opened the project again.
- On Windows, shortcuts keep working when you switch the keyboard language. One set on a key that changes with the language, such as "=" and "^", could stop working after the switch.
- On Windows computers with an NVIDIA graphics card, the app no longer closes just after it starts. This could happen on rare occasions.
- On Windows, when the graphics device stops and you press "Save and restart", the restarted app comes up in front. It hid behind other windows and looked as if it had closed.
- On Windows, the app's window comes up in front when you start it. As the start screen went away, it dropped behind other windows, such as File Explorer.
- On Windows, the app no longer stands still while the file window is slow to open. With a network folder that was slow to answer, the whole app could stop for tens of seconds. It also no longer stops when you open or drop a file from a network folder that cannot be reached, or while it looks for missing media.
- On Windows, a line drawn while the app stands still for a moment stays as you drew it. It could come out straightened or tangled.
- A project with an effect plug-in that never finishes its work now opens without a long stall. It used to stall about a second for every frame under that effect.
- When you use "Convert to linked cut" on cuts made apart, the transform, camera and effect keys of the same name now take the same value. Each cut kept its own, and editing one suddenly changed the other.
- On iPhone and iPad, a stroke drawn with a finger starts rounder, with less of a corner. The straight line it could start as is shorter now.
- With "Anti-alias" on, "Fill" now paints solid right up to the canvas's edge. The outermost row of pixels used to be slightly see-through.
- When you export or import a very long film, the numbers of "In" and "Out" stay on one line. They used to break onto two.
- After you delete every cut that has a conte, a new conte starts with its default name and in sight. It used to take the deleted one's name, and to stay hidden if that one was.
- On an Android device whose first language is Traditional Chinese and that has a second language, the app now starts in Traditional Chinese. It used to start in the second language.
- In the import window, you can drag the edge between the list and the picture to change the width of the list. The edge could not be grabbed before.
- When you drag a panel's tab to the empty part of a tab row, the mark now shows where it will land: at the end. It used to be shown at the front, though the tab landed at the end.
- With a phone held upright and "Interface scale" at 100%, all the tabs of Preferences are in sight. The last one was past the window's right edge, where a finger could not open it. The result of an export, which showed one letter there, can now be read in full.
- The about window, the licenses, a text field's right-click menu and "Preferences" › "System" now read in the language you picked. Some of their words stayed in English.
- The first screen no longer comes up late when you start the app again after it closed unexpectedly, or after you swiped it away on a phone or tablet. The temporary files of the time before are now deleted apart from it.
- With a phone held upright, the preview now stands above in the import window and in "Fit the paper", and the list and settings below take the full width. They used to sit beside the preview and were too narrow.
- In a narrow window, the zoom and rotation buttons above the canvas can all be pressed. Their ends used to slip under the panels open on either side.
- When you copy the camera row together with other rows and paste while on the conte panel's transition row, the camera keys now go to their place in that cut. From the second cut on, they used to land past the cut's end.
- With a phone or tablet held upright, the export window now has its preview above and its settings below, in sight together. On a phone, only the left of the preview used to show, and you had to scroll sideways to the settings.
- When the computer is very busy, the app no longer says that the graphics device has stopped and asks you to restart. It took a slow answer for a stopped device.
- When a narrow screen puts a scrollbar on the button row of the timeline or the Conte panel, the buttons can still be pressed all the way down. The scrollbar used to cover their lower part, and dragging the one on the right moved the row the wrong way.
- The export window always starts with the whole range and the name of the cut or project. The range you had trimmed with "In" and "Out" and the file name you had typed used to stay for the next export, even in another project.
- On Android, a movie's length and frame rate are read right. A movie could end on one empty frame too many, and one of 23.976 or 29.97 fps could be read as 24 or 30.
- On Android, opening a file that cannot be read because the All-Files permission is off now says why at once, with a button to the settings. "Downloading from the cloud" used to go on without end.
- A movie whose pictures come at uneven intervals, such as a screen recording, now comes in whole. Pictures used to go missing, or its end was cut off.
- When a movie's sound starts later than its pictures, the sound is now heard when it should be. It used to be heard that much too early.
- Long sounds are still heard after you save. Very rarely, a sound could go silent in playback and in exported movies after a save, until the project was opened again. If a sound cannot be read, the app now tells you.
- An export goes on to the end even past a frame that could not be drawn. It used to stop there when the graphics card failed on a single frame. You now choose to draw it again or to go on without it, and the cuts and frames left out are listed at the end.
- "Queue" and "Presets" in the export window now open when pressed on smaller laptop and tablet screens too. Folded for want of room, they used to stay shut when pressed.
- When you delete a cut, or duplicate one and undo it, its pictures leave the memory too. Pictures of cuts that were gone used to stay, and memory use grew.
- When you come back to a cut after making, duplicating or deleting one, you are still on the layer you were working on, also when you come back by undoing. You used to be moved to the top layer.
- A "Gaussian Blur" exported with the AE script now blurs in After Effects in nearly the same colors as in the app. Where two colors met, they used to mix differently. It arrives in After Effects as "Fast Box Blur".
- In the import window, press a row's on/off button and drag quickly up or down, and every row you pass now switches, even when the list is long. The list used to scroll, and only the row you pressed first was switched.
- The import window no longer freezes when you bring in many pictures from a shared folder. With 1,500 of them it stood still for about a second. The stutter with a very long run of numbered pictures is fixed as well.
- When the camera is wider than the canvas, an "Image" exported with "Camera view" on now keeps the background you chose around the canvas. That margin used to be covered in half-transparent black.
- Exporting a frame with a picture that cannot be read now always stops and asks you what to do. On rare occasions the picture was left out without asking.
- "Timeline Zoom to Fit" always brings you back to the first frame of the cut. Depending on the size of the window and how far you had scrolled, only the zoom changed and the start of the cut stayed out of view.
- In the Conte panel, the pictures of the panels behind stay while you drag the end of a panel. They used to look empty until you let go.
- On the timeline, the small button that chooses whether to hold or repeat after the frames end now opens its menu as you let go on it. It used to open the moment it was pressed, so a brush of the pen or a drag begun there brought up the menu.
- Importing a malformed brush file no longer puts a file outside the app's brush folder. Deleting such a brush could also delete a file outside that folder; this is fixed too.
- A line drawn on a layer with "Camera Lens Blur" or an FX plugin now shows whole. While you drew, a square part of it sometimes looked empty. Saved pictures were not affected.
- Holding down a shortcut key now turns something on or off only once. It used to switch again and again while held, and a little longer after you let go.
- When an export over an existing file fails, the original file now stays as it was. The file you meant to replace could be deleted too.
