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

## Layers inside a cel and the "Layers" panel

- **One cel can hold several layers** — This is there only for when you want it. If you do not use it, nothing changes from before. Turn on the "Layers" panel in "Settings" › "Panels", press the panel's ＋ and choose "Add inner layer", and the current cel gets a layer of its own. You can draw lines and colors apart, change their order, and merge a layer with the one below. Opacity, blend mode and clipping are set for each layer, and layers can go into folders too. On the timeline, the cel looks like a single picture as before.
- **The "Layers" panel shows the layers alone** — Turn it on in "Settings" › "Panels". It is off to begin with. The current cel unfolds under its layer, and the inner layers under the cel; press an inner layer and you draw on it. You can also unfold every cel, and choose the size of the pictures and the order.
- **Inner layers are handled like the layers of the timeline** — Drag to select several, then move, duplicate or delete them together. Drag up or down over the eye buttons and every layer you pass changes at once. Drop them on another cel and they move to that cel. Each can have a layer color of its own, too.
- **Move between inner layers with keys and fingers** — Shift+↑ · Shift+↓ (or Shift+W · Shift+S) go to the inner layer above or below. They do not leave the cel. With touch, put down one more finger while you flip, and slide up or down.
- **Deleting a cel in the "Layers" panel deletes every block of the cut that shows it** — When you delete a block on the timeline, only that block goes, as before.
- **Keep a cel's set of layers as a preset** — Store the layer names and folders of the current cel in "Inner layer presets", and you can make them in another cel in one go. Layers that are already there are not made twice.
- **The layers inside a cel go into PSDs as separate layers, too** — This is for when you export cels that have inner layers as PSD from "Cels · Timesheet".
- **Choose how the layers inside cels come in when you open a .clip** — Under "Layers inside cels" in the "Open CLIP STUDIO file" window, choose "Attach rows" or "Inner layers". At first "Attach rows" is chosen, which is how it has worked until now; after that, your last choice is.
- When you open a file with inner layers in an earlier version of Anicel, the inner layers show as attached layers. Folders show taken apart, and if a folder had opacity, a blend mode or clipping set, the picture can look different. If you save in the earlier version, they stay turned into attached layers, so please open a copy there.

## New

- **Glow** — Makes the bright parts of a picture shine and spread into what is around them. Add "Glow" from the "Effects" menu › "Video" › "Stylize". Set how bright a part has to be to shine ("Glow Threshold"), how far it spreads ("Glow Radius") and how strong it is ("Glow Intensity"), or tint it in two colors with "A & B Colors". When you export with the AE script, its values go into After Effects' Glow as they are. How it spreads may look a little different there.
  ![Before](glow-before.png)
  ![With "Glow"](glow.png)
- **Nearly 80 new effects** — "Minimax", "Simple Choker" and "Matte Choker" thicken or thin lines; "Linear Wipe", "Radial Wipe", "Iris Wipe", "Gradient Wipe" and "Venetian Blinds" wipe a picture away or in, little by little; and "Drop Shadow", "Radial Shadow", "Mosaic", "Emboss" and "Noise" are here too. "Sharpen" and "Unsharp Mask" make a picture crisper, and "Channel Blur", "Compound Blur" and "Median" soften it. "Gradient Ramp", "4-Color Gradient", "Checkerboard", "Grid" and "Circle" draw patterns, "Luma Key" keys by brightness, and "Unmult" lifts a picture off black or white. Correct colors with "Levels", "Exposure", "Color Balance", "Tritone", "Invert", "Black & White" and more, and bend the picture with "Corner Pin", "Bulge", "Ripple", "Wave Warp", "Polar Coordinates", "Optics Compensation", "Displacement Map" and more. "Fractal Noise" makes cloud-like patterns, "Turbulent Displace" stirs the picture along such a pattern, and "Roughen Edges" roughens its edges. "Beam" and "Ellipse" draw a beam of light and a ring, "Selective Color" corrects each family of colors on its own, "Solid Composite" lays one color behind the picture, and "Transform" moves, turns and skews it. "Focus Lines", "Speed Lines" and "Halftone" draw the lines and dots of comics, "Warp" bends the picture into fifteen shapes, and "Mesh Warp" bends it as you drag the points of a mesh. "Curves" and "Gradient Map" correct colors, "Vignette" darkens the surroundings, and "Cell Pattern" makes patterns like bubbles or crystals. The waves of "Ripple" and "Wave Warp" move without any keys. They are in the "Effects" menu › "Video", by category. When you export with the AE script, their values go as they are into the nearest After Effects effect. The app draws them its own way, so they may look a little different there.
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
- **Take the files in Media back out** — Select a file in "Media" and press "Export" to take it out "As it is" or as WAV. Select several and they all go into one folder.
- **Handle the files selected in "Media" all at once** — Select several and press "Place", "Refresh from file", "Keep inside the project file", "New folder" or "Delete media", and it applies to all of them. The Delete key deletes them too.
- **Put your company's logo on the timesheet** — Add the logo picture to "Media", choose it under "Company logo" in "Work settings", then turn on "Logo" in the "Sheet format" window, and it is printed on every page.
- **Flipping has a new look** — Keep your finger down for a moment and a cross appears around the current cel, with the cels running left and right and the layers up and down. Once you start to slide, only the line in that direction stays.
- **Keep your fingers down for a moment and the gesture is settled by how many there are** — Once it is settled, putting down another finger no longer turns it into a zoom. The wait is 0.4 seconds to begin with; change it or turn it off with "Finger rest time" in "Preferences" › "Input". When you slide right away, it works as before.
- **Drag a whole panel button to the bottom** — All the panels in that one button go in as tabs at the bottom.
- **The stopwatch's numbers grow with the panel** — Choose between seconds and frames, frames, or timecode.
- **Go straight to the cut before or after** — There are now ▲▼ buttons to the right of the timeline's cut button.

## Working with effects

- **Adjust effects right on the canvas** — Select an effect's row and values such as radius, angle and color appear as marks on the canvas. Drag a mark and its value changes.
- **Group effects into folders and name them** — You can also select several and move them, or turn them on and off, all at once.
- **Add an effect to every selected layer** — Select several layers and add an effect, paste one or choose a preset, and it goes onto every layer that can take it. One undo takes them all back.
- **Edit the pictures of all the selected layers at once** — Select several layers and edit colors, erase, paste or transform, and it applies to all their pictures on the current frame. It used to apply only to the one layer you were on.
- **Choose how a value moves after its last key** — On a value's row, press the word after the last key and choose "Repeat", "Ping-pong", "Continue" or "Wiggle". With "Follow…" it follows the value of another row, and if you know your way around, you can write the expression yourself under "Show expression". Keep the movements you use often in "Motion presets".
- **Bring effects in from elsewhere** — A copied effect also pastes as text into a messenger or a mail. Whoever gets it can copy that text and paste it into Anicel to have the same effect. Choose "Import from another project" and you bring in only the effects of a project, without opening it.
- **Effect presets for pictures are included** — Choose "Transmitted light", "Diffusion", "Bokeh", "Evening", "Night", "Underwater", "Flashback", "Film", "Comic", "Focus lines" or "Remove white" under "Presets" in the "Effects" menu.
- **"Bokeh" turns bright points into round lights** — Like the lamps of a street at night or the light between trees, each bright point in a dark picture becomes a round light out of focus. Set the size of the lights with "Blur Radius", a circle or anything from a triangle to a decagon with "Shape", and the color around their rim with "Edge Color".

## Editing right on the conte sheet

- **Add and move cuts and panels on the conte sheet** — The ＋ in the left margin adds a new cut between cuts, and the ＋ at the end of a cut adds a panel. Drag the handle beside a cut or a panel to move it. The ＋ and the handles are not printed.
- **Press a cut's name, length or dialogue to edit it right there** — You used to have to go to that cut and edit it in another panel. The window for the dialogue also sets where a line starts and how long it is.
- **Start right on the conte sheet, even in a cut with no storyboard layer** — Draw in the picture cell, write in the text or drop a photo, and the storyboard layer is made along with it. You used to be told only that there was no storyboard layer, and had to make one on the timeline first. If you leave without writing anything, none is made.
- **The sheet moves along as you play** — When you play with the conte sheet or the timesheet zoomed in and the current place leaves the window, it is brought back into view. It used to move on only when the page changed.
- **Press the cut's length on the timesheet to change it** — Press the length at the top of the timesheet, and the same window opens as on the timeline and the conte sheet.

## Faster

- **Drawing on a layer with a blur is lighter** — Each move of the brush used to blur the layer's whole picture again. Now only the part the brush touches is blurred again. On a rotated layer, too, only the part the brush touches is drawn again.
- **Drawing in a cut with many layers takes less work** — Every move of the brush used to look through all the layers of the cut several times over. Now the layers that have not changed are checked together, once.
- **The line lags less with the brush-shaped cursor on (Windows)** — The cursor's outline used to be drawn along with the app's screen, so the line fell further behind the pen while other programs kept the machine busy. Now the outline moves on its own. This is for when "Cursor" is set to "Brush" in "Preferences" › "Display".
- **Blurs are faster** — On a picture drawn on only part of the frame, "Gaussian Blur" and "Directional Blur" are drawn about two to three times as fast. "Directional Blur" is that much faster on a picture that fills the frame, too.
- **Moving between cuts stalls less in works with a great many cuts** — The later in the work a cut stood, the longer the screen used to stall as you chose it in the cut list (Surface Pro 11, late in a work of 1,500 cuts: 0.11 to 0.16 s). Now the last cuts come up as promptly as the first.
- **Adding or deleting a layer stalls less in works with a great many cuts** — The stalls when you did so, or undid it, are down from 0.05 to 0.14 s to 0.01 to 0.04 s.
- **The timeline stutters less as you scroll it sideways** — In a cut with many layers and a long run of frames, scrolling the timeline sideways used to be jerky. Less is now worked out again at each step, so it moves more smoothly than before.
- **The Conte panel is lighter in works with many cuts** — With a great many cuts, the screen used to stall for a moment when you deleted cuts, undid that or zoomed. Now only the panels in sight are prepared, so it stalls less.
- **Dragging the end of a panel or a cut in the Conte panel follows your hand more smoothly**
- **Numbered pictures import faster** — Each file used to be read twice. Now it is read once, and TGA files are decoded faster (Surface Pro 11, 83 TGA files of 15 MB each: 7 s to 2 s). PNG files come in about 1.2 to 1.8 times as fast, too.
- **PSDs with many layers come in faster, on half the memory or less** — When a PSD was opened out into layers, every layer used to be unpacked at once and then cut one by one. Now layers are unpacked only as they are needed, and several are cut side by side. Exporting a PSD takes less memory too.
- **The screen stutters less while a large .clip opens** — While a .clip with 194 vector layers opened over 17 seconds, the screen used to stand still for about 4 seconds in all. Now it is 0.2 to 0.4 seconds (Surface Pro 11). Opening takes as long as before.
- **The export window stalls the screen less** — The short stalls when you first opened the export window after starting the app, and when you pressed "Image", are shorter. The short freezes during an export while other programs keep the machine busy are reduced too.
- **Movies export faster** — The export is about a tenth faster (Surface Pro 11), and the screen stutters less while it runs.
- **Numbered PNGs export faster** — Several of a run are processed at once (Surface Pro 11, 24 pictures of 1920×1080 with large files: 5 to 6 s down to 1.2 to 1.6 s).
- **Long lists open at once in works with a great many cuts** — With 1,500 cuts they used to stall for 0.24 to 0.3 s; that is gone (Surface Pro 11).

## Improved

- **"Change Color" and "Change to Color" pick the colors that look alike** — Choosing the red of a coat could change the skin as well, and turning a color changed how bright it was. Now the colors that look alike are picked together, and turning a color keeps its brightness. The same values pick a different range, so please look over "Matching Tolerance" and "Hue Tolerance" in projects made in an earlier version. "Tint" comes out a little darker in reds and blues and a little lighter in greens, and "Mask Feather" of a "Mask" spreads a little less. Where a "Track matte" is set to "Cut by luminance", reds and blues let a little less through, and greens a little more.
- **Pictures the timesheet does not name are pointed out** — When you bring in a timesheet, a picture with no cel on it is placed on no frame. It used to happen without a word. Now you are told how many there are and on which layer. The pictures stay in their layers.
- **A window's number is edited in its own box** — Pressing a number box used to open the number pad. Now you type in it, select by dragging and delete, as in any text box. The pencil at the right of the box opens the pad. Tab takes you to the next number. The canvas and camera sizes, a new cut, the frame rate, a sound's "Offset" and the rest all work the same way.
- **The camera's "Scale" is the size of its frame** — The number used to grow as you made the frame smaller. Now a smaller frame has a smaller number, as with the transform of any other layer. Files you made before open looking just as they did.
- **A camera move that goes on is written once** — When the same move goes on through a key, the fixed text of the timesheet's memo column and of the conte sheet writes it as one, "A~C T.U". With no key between, it is "A-B T.U" as before. A pan that goes and comes back, and a rotation that turns the other way, are written as two.
- **Quick presses in a row all count** — On a slow screen, pressing + and − or the page buttons quickly could lose a few of the presses. Now each one counts.
- **"Convert to linked cut" shows everything it changes** — It used to list only the drawings and effects that would change. Now the layer settings, such as blend mode and opacity, and the keys are listed in the window too, before you convert.
- **You can save even when a picture cannot be read** — A single damaged or unreadable picture used to stop the whole save. Now you are told which picture it is, and choose whether to read it again, save without it, or cancel. A picture left out is tried again at the next save. Autosave leaves it out and tells you afterwards.
- **Drag a panel by its button** — You used to have to catch the thin band above the button. Now drag a button on a side strip, or a panel's tab, just as it is. Let go inside the button and it is pressed, as before.
- **Projects open with the whole canvas fitted to the screen** — The paper used to open at its real size in the top left corner of the canvas, so only one side of a large one was in sight. Now it opens as though you had pressed "Fit to View". Until you first press on the canvas, it is fitted again as you resize the window or open and close panels; after that, the view stays where you left it.
- **Groups of buttons stand apart** — Only thin lines used to part the buttons on the left, right and top strips. Now each group sits on a pill-shaped ground of its own. On the top strip, the buttons of the panels you placed at the bottom stand in one group, with a vertical line between the buttons that are always there and the others.
  ![Before](strips-before.png)
  ![Now](strips.png)
- **The strips lose their ground, and the buttons float over the canvas** — Strips used to take up the left, right and top of the window. Now only the groups of buttons stay over the canvas, so the canvas runs to the window's edges, and you can draw in the gaps between the groups. If you prefer the strips, turn on "Toolbar background" in "Preferences" › "Display".
  ![As it starts](strips-alone.png)
  ![With "Toolbar background" on](strips-ground.png)
- **Buttons that are on stand out** — Only the icon's color used to change. On the left, right and top strips, a button that is on is now a circle filled with the accent color.
- **A flatter, cleaner look without outlines** — The lines around the groups of buttons on the canvas, around the bottom panel and around the color circles are gone.
- **The New Layer button asks which kind** — Pressing it used to make an animation layer at once, and the other kinds were behind the arrow beside it. It now opens a list of the layers you can add, and the arrow is gone. The shortcut still makes one at once.
  ![The list it opens](add-layer.png)
- **The playback buttons stand down the left of the panel** — They used to share the top row of the timeline and the Conte panel, and on a narrow screen only a few of the other buttons were in view. They are now at the left edge, and the top row shows more of the others. The playback speed and "Show X-sheet" are on the tab row at the bottom, to the left of "Collapse".
  ![The left end of the timeline](playback-buttons.png)
- **Fast lines are joined with curves** — When the pen moves very fast, the places it is read at lie far apart, and a line could look angular. They are now joined with curves, as in CLIP STUDIO PAINT. This is on from the start, and "Curve fast strokes" in "Preferences" › "Input" turns it off.
- **The tablet's signals can be read directly (Windows, experimental)** — Turn on "Read the tablet's signals directly" in "Preferences" › "Input", and the signals are read before the tablet's driver evens them out, so the line can follow the pen sooner. When first turned on, some fifteen strokes go as before while the app works out how to read the tablet, and nothing changes on a tablet it cannot read. Turn it off if the line strays or the pressure is wrong. It is off to begin with.
- **Textures of imported brushes are drawn at their own size** — The texture picture of a brush imported from CLIP STUDIO PAINT or Photoshop used to be laid reduced to 256 pixels, so its pattern came out small, and one that was not square left empty bands. It is now laid at its own size, with no bands. Please import Photoshop brushes you brought in before once more.
- **Imported CLIP STUDIO PAINT brushes draw closer to their original line** — Brushes whose gap was set to wide, normal or narrow used to come in with a different gap, spray brushes stamped one large shape instead of small dots, and a tilted brush tip leaned the other way. Gap, spray, angle, density, paper texture and the start and end of a line are now read the way CLIP STUDIO PAINT uses them. Brushes you imported before stay as they are. To use them as they are read now, import them once more.
- **PSDs numbered in a row come in as the frames of one layer** — PSDs grouped by number, such as A1, A2 and A3, used to come in only with each one opened out into its layers. Now choose "Merge layers" under "Options" in the import window, and they come in as frames 1, 2 and 3 of one layer.
- **Left open and idle, the app no longer keeps your Mac awake** — The app used to hold the sound device all the time, so a Mac did not go to sleep by itself while the app was merely open. Now it lets go after five minutes without your touch, and takes it again when you come back. It does not let go while sound is playing.
- **The app now needs a newer operating system** — from this version on it runs on macOS 15, iOS and iPadOS 17, and Android 13 or later. Devices below that cannot get the new version, but the app already installed on them keeps working.
- **A new cut is always made one second long** — It used to be 24 frames whatever the frame rate. In a 30 fps work it is now 30 frames.
- **Strokes on the sheets go on into the next cell** — On the conte sheet and the timesheet, a stroke used to break off where it crossed into another cell. Now it goes on.
- **The stamps of widely spaced brushes land evenly** — The gaps between them used to narrow at times, depending on how fast the pen moved. Now they always land at the gap you set. The gaps of the brushes you have been using were adjusted so that they look the same. The gap number you see in the settings may therefore be smaller than before.
- **Line width changes more smoothly with pressure**
- **The first ink shows sooner when you start a line with Apple Pencil (iPad)**
- **The end of a cut can be pulled further in** — When you pull in the end of a cut in the Conte panel, its panels get shorter one after another from the last, and each keeps at least 1 frame.
- **The colors of "Tint" change a little** — The way it measures brightness now matches the colors of the screen. In projects made in an earlier version, too, the same values may show in slightly different colors.
- **The soft edges of masks change a little** — The width they spread over is now measured the same way as in the blur effects. In most cases you will not notice the difference.
- **Set the scene name on all the selected cuts at once** — Select several cuts, change the scene in the cut editing window, and it changes on all of them. The cut name changes only on that one cut.
- **Move the whole picture by 1 px** — There are now ▲▼◀▶ buttons to the right of the color edit button in "Edit". You do not have to select anything, and if you select several cels they all move together.
- **The timeline and the Conte panel fold to a single line wherever you put them** — They used to disappear when you folded them at the side. The "Layers" panel, too, shows the current cel and the inner layer you are on in two lines when folded.
- **Button icons are simpler, and fill in when they are on** — The icons of the panels, the layer rows and the menus are redrawn to be easier to tell apart. An outline is off and a filled icon is on, so you can tell without looking at the color. The eye of a hidden layer, a muted speaker and an unused track matte show as outlines too. Buttons that open a panel have a window-shaped frame around them, so they stand apart from the tool buttons, and the four attached layer items each have a picture of their own.
- **The start of a fast finger stroke is joined with a curve (iPhone · iPad)** — Turn it off with "Curve the start of finger strokes" in "Preferences" › "Input". On iPhone and iPad it is on from the start, and while it is on, the first part of a line shows a little later. On other devices it is off.
- **PSDs open closer to how they were made** — 16-bit and 32-bit PSDs now open with their layers, too. A PSD saved with its layers merged opens as a single picture.
- **Turning a row into a storyboard extends the cut to the end of that row** — Blocks that run past the end of the cut are not cut off.

## Fixed

- A drawing you move or copy while a save is running is no longer lost. If that save was writing the whole file anew, the drawing could be lost, and no save after it went through.
- A stroke drawn right after you move to another frame or cut is no longer left out of a save. If you saved before the screen had caught up, the stroke could be missing from the file, with nothing said.
- A stroke drawn the moment you step to the next frame no longer disappears. It is drawn on the new frame from its first point.
- Right after stepping to another frame, a stroke, an undo and another stroke made in quick succession now happen in the order you made them. The undo could be lost, and the first stroke stayed. A stroke drawn while an undo was taking you to another frame could also vanish. It now stays, on the frame you were taken to.
- When a project's file has gone missing and saving on the way out fails, the window stays open. It used to close even though nothing had been saved.
- On a Mac, clicking the red close button with unsaved work now asks whether to save first. Before, the window vanished without asking, and the app stayed in the Dock, where clicking its icon did not bring the window back.
- Closing the app or a project's tab in the middle of a stroke, or with text you have not confirmed yet, now asks whether to save first. Before, if nothing else was unsaved, it closed without asking and that stroke or text could be lost.
- In a project kept in a synced folder, the screen no longer stops for two to five seconds as you draw or flip through frames. It could as a save began, and a little after one, while the sync app was reading the project file.
- A picture copied from another project and pasted now stays as it is after you close that project. Once you had closed it and looked through many other pictures, the pasted one could look empty or fail to save.
- On Windows computers with an NVIDIA graphics card, the app no longer closes just after it starts. This could happen on rare occasions.
- On Windows, the app no longer stands still while the file window is slow to open. With a network folder that was slow to answer, the whole app could stop for tens of seconds. It also no longer stops when you open or drop a file from a network folder that cannot be reached, or while it looks for missing media.
- A project with an effect plug-in that never finishes its work now opens without a long stall. It used to stall about a second for every frame under that effect.
- When the computer is very busy, the app no longer says that the graphics device has stopped and asks you to restart. It took a slow answer for a stopped device.
- A movie whose pictures come at uneven intervals, such as a screen recording, now comes in whole. Pictures used to go missing, or its end was cut off.
- Long sounds are still heard after you save. Very rarely, a sound could go silent in playback and in exported movies after a save, until the project was opened again. If a sound cannot be read, the app now tells you.
- An export goes on to the end even past a frame that could not be drawn. It used to stop there when the graphics card failed on a single frame. You now choose to draw it again or to go on without it, and the cuts and frames left out are listed at the end.
- Exporting a frame with a picture that cannot be read now always stops and asks you what to do. On rare occasions the picture was left out without asking.
- Importing a malformed brush file no longer puts a file outside the app's brush folder. Deleting such a brush could also delete a file outside that folder; this is fixed too.
- When an export over an existing file fails, the original file now stays as it was. The file you meant to replace could be deleted too.
- Playback goes on when the speaker or earphones you chose are disconnected. The screen used to come to a stop. It now carries on with the system's default device, and goes back when you reconnect yours.
- If the microphone you chose is disconnected while you record, the recording carries on with the system's default microphone and you are told. The recording used not to carry on.
- When you save right after filling a large area, the fill is saved with it. It used to be left out if you saved before it was worked out.
- When drawings you edited apart after unlinking cuts would change as you link them again, the window now shows those drawings. They used to change to the origin's without a word. Undoing after linking again used to leave the drawings empty; that is fixed too.
- Drawings no longer disappear when you move, paste or delete blocks or change a layer's type on linked layers, on layers you have unlinked or in linked cuts. Synced attached layers in the other cuts also no longer end up empty when you delete the first of the linked cuts or unlink them.
- When you open a file whose drawings went empty because the source of a linked paste was deleted and the file then saved, you are asked whether to put back the drawings still in the file.
- Pressing another button or key in the middle of a line no longer makes the line disappear. The line stays up to the moment you pressed, and the button works at once. When you moved to another layer, hid the layer, deleted a block or pressed play, the whole line used to vanish, and undo did not bring it back.
- A project can be saved even when its copy of a file kept inside it is gone. It used to block every save. If the original file is gone too, it shows as "File missing" in "Media".
- You can go on working even when the temporary file of a drawing that undo needs is gone. Undo used to stay stuck at that point; now you can clear just the undo history and move on.
- A cel duplicated after you resized the canvas stays as it was even if you undo past the resize and redo. It used to become an empty cel.
- Pressing Enter after drawing on the conte sheet or the timesheet no longer changes the picture on the canvas. The stroke you had last drawn on the canvas, not the sheet, used to be drawn again.
- Cuts you selected by dragging from the empty space between cuts and then deleted come back with undo. They used not to come back.
- When you drag a panel in the Conte panel to another cut, the handwriting on it goes along. It used to be lost.

To see everything, down to the small fixes, please see the update history on the website.
