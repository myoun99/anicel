## What's new in this version

## Changed thanks to your feedback

We heard that you would like the on-screen scroll bars gone, and made a setting that hides them.

- **You can hide the canvas's scroll bars** — Turn off "Canvas scroll bars" at the bottom of "Preferences" › "Display". The scroll bars go from the canvas, the viewer, the timesheet and the like, and you can draw where they were. Those of the timeline and the conte stay.

We heard that every panel should have a minimize button of its own, and gave the panels one that folds them.

- **Fold panels to a single line** — The panels on the left and right now have the timeline's "Collapse" button on their tab row too. Press it and only the tabs stay; press a tab on the folded line to open the panels again. What you fold stays folded the next time you start the app.

We heard that the pressure curve belongs with the brush's settings and was hard to set, and changed where it is and how it looks.

- **Set the pressure curve in "Tool settings"** — Its button used to stand beside the size and opacity bars. It is now at the end of the "Size" and "Opacity" rows in "Tool settings". What is off is dimmed, and can be adjusted once you turn it on. "Blend mode" can be chosen in "Tool settings" too.

We heard that strokes look shaky even with the stabilizer off, and changed how the pen's position is read.

- **The pen's position is read more finely (Windows)** — It used to be read in whole screen pixels. Now it is read finer than a pixel, as the tablet reports it.

We heard that the line trails the pen a little, and made a new way for it to reach the screen.

- **The line stays closer to the pen (Windows)** — The line you are drawing now goes straight to the screen instead of by way of the app's window.

## New

- **Glow** — Makes the bright parts of a picture shine and spread into what is around them. Add "Glow" from the "Effects" menu › "Video" › "Stylize". Set how bright a part has to be to shine ("Glow Threshold"), how far it spreads ("Glow Radius") and how strong it is ("Glow Intensity"), or tint it in two colors with "A & B Colors". It is made to match the Glow in After Effects, and carries over as it is when you export with the AE script.
- **Nearly 50 new effects** — "Minimax" and "Simple Choker" thicken or thin lines; "Linear Wipe", "Radial Wipe", "Iris Wipe" and "Venetian Blinds" wipe a picture away or in, little by little; and "Drop Shadow", "Mosaic", "Emboss" and "Noise" are here too. "Gradient Ramp", "4-Color Gradient", "Checkerboard", "Grid" and "Circle" draw patterns, "Luma Key" keys by brightness, and "Unmult" lifts a picture off black or white. Correct colors with "Levels", "Exposure", "Color Balance", "Tritone", "Invert", "Black & White" and more, and bend the picture with "Corner Pin", "Bulge", "Ripple", "Wave Warp", "Polar Coordinates", "Optics Compensation" and more. The waves of "Ripple" and "Wave Warp" move without any keys. They are in the "Effects" menu › "Video", grouped as in After Effects, and their values carry over as they are when you export with the AE script.
- **Folders come in as bundles** — Each folder you open stands in the import window as one bundle, and the pictures, sounds and timesheets in it go into the cut whose number is in the folder's name. If there is no such cut, one is made at the size of the cels. For each bundle you can correct the cut number, or send it to a folder in the current cut, a new project or the media pool instead. You can also make an "Empty bundle" and drag rows into it. On Windows, macOS and Linux you can open several folders at once.
- **The camera's moves are written on the canvas** — Between every two keys you now read "PAN", "T.U" and the like, along the path the top left corner of the camera takes, the corner a key's name stands at. An arrowhead stands wherever the path reaches a key, so you can see which way it goes. Pictures you export with the camera work show the same.
- **"Burn-In" prints the cut's name and the time over the picture** — Open the "Cut" row in the Conte panel and "Burn-In" is at the bottom. Turn on its fx and three lines appear at the top right of the picture: the cut's name with its conte panel's number, the time in the cut, and the time in the whole film. They are in playback and in video export too. On the canvas you can drag all three together, change their size, "Text Colour" and "Box Colour", and set keys.

## Improved

- **Blurs are faster** — On a picture drawn on only part of the frame, "Gaussian Blur" and "Directional Blur" are drawn about two to three times as fast. "Directional Blur" is that much faster on a picture that fills the frame, too.
- **Drawing on a layer with a blur is lighter** — Each move of the brush used to blur the layer's whole picture again. Now only the part the brush touches is blurred again. On a rotated layer, too, only the part the brush touches is drawn again.
- **Numbered pictures import faster** — Each file used to be read twice. Now it is read once, and TGA files are decoded faster (Surface Pro 11, 83 TGA files of 15 MB each: 7 s to 2 s). PNG files come in about 1.2 to 1.8 times as fast, too.
- **Pictures the timesheet does not name are pointed out** — When you bring in a timesheet, a picture with no cel on it is placed on no frame. It used to happen without a word. Now you are told how many there are and on which layer. The pictures stay in their layers.
- **A window's number is edited in its own box** — Pressing a number box used to open the number pad. Now you type in it, select by dragging and delete, as in any text box. The pencil at the right of the box opens the pad. Tab takes you to the next number. The canvas and camera sizes, a new cut, the frame rate, a sound's "Offset" and the rest all work the same way.
- **The camera's "Scale" is the size of its frame** — The number used to grow as you made the frame smaller. Now a smaller frame has a smaller number, as with the transform of any other layer. Files you made before open looking just as they did.
- **A camera move that goes on is written once** — When the same move goes on through a key, the fixed text of the timesheet's memo column and of the conte sheet writes it as one, "A~C T.U". With no key between, it is "A-B T.U" as before. A pan that goes and comes back, and a rotation that turns the other way, are written as two.
- **Quick presses in a row all count** — On a slow screen, pressing + and − or the page buttons quickly could lose a few of the presses. Now each one counts.
- **"Fill Beyond Canvas" fills what nothing closes, too** — An area that nothing closed outside the canvas used to be refused with a notice. Now it is filled up to the pasteboard's edge.
- **You are told what a paste had no place for** — When you copy several rows and paste them low down, or paste keys of a row this cut does not have, whatever has nowhere to go is left out. It used to happen without a word. Now you are told how many were not pasted.
- **"Convert to linked cut" shows everything it changes** — It used to list only the drawings and effects that would change. Now the layer settings, such as blend mode and opacity, and the keys are listed in the window too, before you convert.
- **The Conte panel is lighter in works with many cuts** — With a great many cuts, the screen used to stall for a moment when you deleted cuts, undid that or zoomed. Now only the panels in sight are prepared, so it stalls less. The picture also stops less while the conte of a very long work plays.
- **Select a range on the conte panel's "ACTION" row** — Delete, copy or cut the words of several cells at once, and paste them on others. Drag the words you selected to swap them with those of other cells. The cells' pictures and lengths stay as they are.
- **The New Layer button asks which kind** — Pressing it used to make an animation layer at once, and the other kinds were behind the arrow beside it. It now opens a list of the layers you can add, and the arrow is gone. The shortcut still makes one at once.
- **The playback buttons stand down the left of the panel** — They used to share the top row of the timeline and the Conte panel, and on a narrow screen only a few of the other buttons were in view. They are now at the left edge, and the top row shows more of the others. The playback speed and "Show X-sheet" are on the tab row at the bottom, to the left of "Collapse".
- **Scribble writes only in the box you are typing in (iPad)** — It used to look for handwriting each time Apple Pencil touched the canvas or a button too. Now tap a box to open it, then write in it by hand.

## Fixed

- A drawing you move or copy while a save is running is no longer lost. If that save was writing the whole file anew, the drawing could be lost, and no save after it went through.
- In a project kept in a synced folder, the screen no longer stops for two to five seconds as you draw or flip through frames. It could as a save began, and a little after one, while the sync app was reading the project file.
- Changing a setting, a brush or a panel no longer waits for the disk. On a slow disk, the screen could stop for a moment.
- A picture copied from another project and pasted now stays as it is after you close that project. Once you had closed it and looked through many other pictures, the pasted one could look empty or fail to save.
- Pictures of different sizes brought in with a timesheet now all go into their own cels on it. Only those of the first size did, and the rest stood on rows of their own.
- On Windows, shortcuts keep working when you switch the keyboard language. One set on a key that changes with the language, such as "=" and "^", could stop working after the switch.
- On Windows, when the graphics device stops and you press "Save and restart", the restarted app comes up in front. It hid behind other windows and looked as if it had closed.
- A project with an effect plug-in that never finishes its work now opens without a long stall. It used to stall about a second for every frame under that effect.
- When you use "Convert to linked cut" on cuts made apart, the transform, camera and effect keys of the same name now take the same value. Each cut kept its own, and editing one suddenly changed the other.
- On iPhone and iPad, a curve drawn quickly with a finger is round from its very start. It used to start as a straight line.
- With "Anti-alias" on, "Fill" now paints solid right up to the canvas's edge. The outermost row of pixels used to be slightly see-through.
- When you export or import a very long film, the numbers of "In" and "Out" stay on one line. They used to break onto two.
- After you delete every cut that has a conte, a new conte starts with its default name and in sight. It used to take the deleted one's name, and to stay hidden if that one was.
- On an Android device whose first language is Traditional Chinese and that has a second language, the app now starts in Traditional Chinese. It used to start in the second language.
- In the import window, you can drag the edge between the list and the picture to change the width of the list. The edge could not be grabbed before.
- With a phone held upright and "Interface scale" at 100%, all the tabs of Preferences are in sight. The last one was past the window's right edge, where a finger could not open it. The result of an export, which showed one letter there, can now be read in full.
- With a phone held upright, the preview now stands above in the import window and in "Fit the paper", and the list and settings below take the full width. They used to sit beside the preview and were too narrow.
- When you copy the camera row together with other rows and paste while on the conte panel's transition row, the camera keys now go to their place in that cut. From the second cut on, they used to land past the cut's end.
- With a phone or tablet held upright, the export window now has its preview above and its settings below, in sight together. On a phone, only the left of the preview used to show, and you had to scroll sideways to the settings.
- When the computer is very busy, the app no longer says that the graphics device has stopped and asks you to restart. It took a slow answer for a stopped device.
- When a narrow screen puts a scrollbar on the button row of the timeline or the Conte panel, the buttons can still be pressed all the way down. The scrollbar used to cover their lower part, and dragging the one on the right moved the row the wrong way.
- The export window always starts with the whole range and the name of the cut or project. The range you had trimmed with "In" and "Out" and the file name you had typed used to stay for the next export, even in another project.
- On Android, a movie's length and frame rate are read right. A movie could end on one empty frame too many, and one of 23.976 or 29.97 fps could be read as 24 or 30.
- An export goes on to the end even past a frame that could not be drawn. It used to stop there when the graphics card failed on a single frame. You now choose to draw it again or to go on without it, and the cuts and frames left out are listed at the end.
