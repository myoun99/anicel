## What's new in this version

## Changed thanks to your feedback

We heard that you want to open a digital timesheet (XDTS) together with its drawings, and worked on both opening and exporting them.

- **Open digital timesheets (XDTS and TDTS)** — Bring one in with your drawings and the timeline follows the sheet, along with the cut length, dialogue, camera moves and transitions.
  ![A timeline laid out as the sheet says](sheet-timed.png)
- **Open a timesheet by itself to retime the current cut** — On a cut that already has its drawings, open just one XDTS or TDTS: the drawings stay as they are, and their timing, the cut length, dialogue and camera change to match the sheet. Cels are matched by name, and you choose whether layers that aren't on the sheet are left alone, hidden or deleted.
- **A timesheet of several cuts comes in at once** — Each sheet lands on the cut with its number, and the cuts in one file come in as linked cuts. If a sheet holds several tables, you pick one as you import it. Open the timesheet first and bring the pictures later, and they go into its blank cels.
- **Exported timesheets carry the camera and transitions** — Exported XDTS and TDTS files now carry the camera layer's moves and the cut's transitions (F.I, F.O, O.L). A TDTS also carries the timesheet memo.
- **An exported XDTS opens correctly in Toei Animation's digital timesheet** — PAN and other instructions show by name there. One with a start and end name was drawn as a fade-in, and empty dialogue cells printed "SYMBOL_NULL_CELL".
- **The "Cels" tab is now "Cels · Timesheet"** — The export window's tab names the timesheet too, so the XDTS and TDTS export is easier to find. What is inside it has not changed.
  ![Now](export-tabs.png)

We heard that an attach layer should show in a color of its own, and made layer colors.

- **Layer color** — Shows a layer in two colors: black in its layer color, white in its sub color, while the drawing itself stays as drawn. Turn it on from the "Layer" pill on the timeline, and keep the two colors you use often as a preset to apply them at once. Presets can be shared as files (.anipreset). Exported with the AE Script, it looks in After Effects as it does in the app.
  ![A shadow layer drawn in black, shown in blue](layer-color.png)
  !["Layer Color" in the "Layer" pill](layer-color-menu.png)

We heard that you want to paste a picture copied in another program, and the app now shares the clipboard with other programs.

- **Paste a picture copied in another program** — Paste a screenshot, or a picture copied in another app, and it comes in as a new layer over the one you picked. "Open File" › "Clipboard" opens one too. A picture copied in the app can be pasted into other programs as well. Only what was copied in the app could be pasted before.

We heard that lines come out jerky, and changed two things.

- **Fixed how brush spacing works** — Small brushes used to be stamped wider apart than you set (a 20 px brush set to 1% was really 5%). Every size now uses exactly the spacing you set.
- **Lowered the default spacing from 5% to 1%** — This applies to ordinary brushes; textured ones such as pencils stay at 5%. The smallest spacing you can set also went from 1% to 0.1%.

We heard that you want to adjust how many onion skin drawings show, and changed how it starts and its panel.

- **Onion skin starts with four drawings each way** — It used to show only one before and one after. It now shows four before and four after, the farther the fainter. Settings you have already changed stay as they are. The number of drawings, their colors and their opacity are set in the "Onion skin" panel. In the factory layout, the "Onion skin" button on the right strip opens it.
- **The bars can be grabbed on a phone held upright** — The bars of the "Onion skin" panel were too narrow there. They are wide enough now.

We heard that it was hard to tell what the brush size's − and + buttons go by, and put it on the buttons.

- **The brush size's − and + say what they follow** — Hover over a button, or press and hold it, and its tooltip says that it follows the sizes in the "Tool size" panel. The order of the sizes has not changed.

We heard that the Android app from our site would not open, and replaced the file.

- **The Android app on our site was replaced (December 19)** — The 1.0.0 file we first put up opened onto a notice to get the app from Google Play instead. If you have that file, download it again and install it over the old one, with no need to remove that first.

## New

- **Anicel now speaks Traditional Chinese** — Choose it under "Language" in "Preferences". If you have never picked a language, a device set to the Chinese of Taiwan, Hong Kong or Macau shows it from the start. It used to show Simplified Chinese.
- **Masks** — Draw a shape on a layer and only the picture inside it shows. Add "Mask" from the "Effects" menu › "Video" › "Keying", pick a "Shape" (Rectangle, Ellipse, Regular Polygon, Polygon or Lasso), press "Draw" and draw it on the canvas. Soften its edge with "Mask Feather", and set "Mask Expansion", "Mask Opacity" and "Inverted". A layer can wear several, combined by their "Mode" (Add, Subtract, Intersect), and they can be keyed to move. The AE Script export writes them as After Effects masks.
  ![The picture of a layer](mask-before.png)
  ![An ellipse drawn on it, its edge softened](mask.png)
- **Track mattes** — Show a layer through the shape of another layer's picture. Press the layer's "Track matte" button in the timeline and pick the layer to borrow the shape from, or drag a line from the button to that layer. Cut by where it is drawn ("Cut by alpha") or by how bright it is ("Cut by luminance"), and "Invert" it. The layer that lends its shape can be hidden. The AE Script export writes it as an After Effects track matte.
  ![The layer that lends its shape](matte-shape.png)
  ![The layer to show through it](matte-picture.png)
  ![With the track matte on](matte.png)
- **Split cuts into a new project** — The "Cut" menu now has "Split cuts into a new project (all in one)" and "Split cuts into new projects (one per cut)". The cuts you picked (or the current cut when none is picked) are copied into a new project in a new tab, and the project they came from stays as it was. The SE rows, transitions and track effects that play over those cuts go along for that stretch, and linked cuts split out together stay linked. A cut joined to the one before by an O.L keeps that length empty in front of it. The new project takes the frame rate, camera size, sheet header and other project settings of the first one, and projects split one per cut are named after their cut.
  ![The "Cut" menu](cut-split.png)
- **Effect presets** — Effects you often use together can be kept under a name and put on at once. Pick the effects' headers on the timeline, open the "Effects" menu › "Presets" › "Manage presets" and press "Add a preset of the selected effects"; from then on, pressing its name in "Presets" puts them on the current row. In the same window each preset has its own buttons to rename it, export it as a file (.anipreset) and delete it, and dragging reorders them. "Import from a file…" brings an exported one in. Presets stay on this device and work in every project.
- **Four color effects from After Effects** — In the "Effects" menu › "Video", "Color Correction" now has "Tint", "Change Color" and "Change to Color", and "Generate" has "Fill". Their values and results match After Effects, and the AE Script exports them as the same effects.
- **An "Effect Opacity" on every effect** — Brightness & Contrast, Hue/Saturation, Gaussian Blur, Directional Blur, Radial Blur, Camera Lens Blur and Linear Color Key now have an "Effect Opacity" as their last setting. At 100% the effect is as it was, and the lower it goes the more of the picture before the effect is mixed in. It can be keyed over time, and the AE Script export writes the same value. Files made before open looking as they did.
  ![100%](effect-opacity-100.png)
  ![50%](effect-opacity-50.png)
  ![0%](effect-opacity-0.png)
- **A "Border Type" for the edges of a blur** — The "Repeat Edge Pixels" box of Gaussian Blur and Camera Lens Blur is now a "Border Type" of four, and Directional Blur and Radial Blur have it too. What lies past the paper is read as empty (Black), as the edge pixel drawn out (Replicate), as a mirror image (Reflect) or as the opposite side (Wrap Around). In files made before, a box that was on opens as Replicate and one that was off as Black. What After Effects lacks is exported as the nearest it has, and the end of the export tells you on which layer.
  ![Black](border-type-black.png)
  ![Replicate](border-type-replicate.png)
  ![Reflect](border-type-reflect.png)
  ![Wrap Around](border-type-wrap-around.png)
- **Split a position into X and Y** — Press "Separate Dimensions" on the "Position" row and it becomes "X Position" and "Y Position", each with its own keys and easing. Press it again to join them. A file saved this way still opens in 1.0.0: it shows one position, which moves straight only where X and Y ease differently.
- **The timesheet as a TDTS file** — "Timesheet format" in the export window's "Cels · Timesheet" tab now offers "TDTS". Where an XDTS export is two files, one for ACTION and one for CELL, a TDTS holds both in one, with the dialogue, camera work, ringed numbers and books. A group of linked cuts goes out as one file with a sheet for each cut. DF, FOG, Blur, S.I and instructions you made yourself are not written in the camera work. The sheet always has at least cels A to G, two SE columns and two camera columns, and the episode, its title and the artist go in their own boxes. In the preview you can turn through the sheets of linked cuts.
  ![The timesheet format in the export window](export-tdts.png)
- **Add your sheet to a TDTS you were given, as a tab** — With "Timesheet format" on "TDTS", pick "Tab in an existing file" and your timesheet goes into the same cut's sheet in the file you were given, as a new tab named by the label you picked. What was there stays as it is, and the result is saved as a new file, never over the one you were given. If a tab of that name is already there, you are asked whether to replace it or add another.
- **End file names with the letters of the process label** — Under "Naming" in the export window's "Cels · Timesheet" tab, set "Suffix" to "Process label" and each correction gets its own letters: LO goes out as A1.png, the director's correction of LO as A1e.png. It starts as before, with the suffix you type yourself.
- **A "Strength" for direction blocks** — Blur, DF, FOG and S.I blocks on a direction layer can now be given a "Strength" (Weak, Medium or Strong). It is written after the name on the timeline block and on the timesheet (paper and XDTS), in the sheet's language, like "DF(強)"; with none picked only the name is written, as before. Blocks of different strengths are different drawings. The instruction list of a new project now has Blur and no longer has PAN UP, PAN DOWN and 回転 (projects you already made keep their list, and the 回転 a turning camera writes on the sheet stays).
  ![A DF block set to strong](direction-strength.png)
- **The conte sheet follows the playhead** — The "Conte Sheet" panel turns to the page of the cell the playhead is on and washes that cell's cut name and time in a light accent colour, as the timesheet does its current row (the picture is left clear). It does so during playback too. The "Timesheet" panel now works the same way and follows when nothing is playing as well. Both move only when the playhead comes onto another page or cut, so scrolling to another page during playback is no longer undone at once.
  ![The cut name and time of the playhead's cell, in the accent colour](conte-playhead.png)
- **PSD in "Save as"** — The image formats of "Save as" are now those of the export window's "Image" tab, so a frame can be saved as a PSD too. The PSD keeps the frame's rows as separate layers, and anything it could not hold is told once it is saved.
- **The keys of tool modifiers can be changed** — The "Keyboard shortcuts" window now lists, under "Canvas" › "Tools" › "Tool modifiers", "Constrain (one way · 45° · ratio)", "Add to the selection", "Subtract from the selection", "Scale from the far corner", "Draw from the centre" and "Grab the text box while typing", and every tool follows the keys set there. A key held before you press belongs to the canvas (pan, rotate, eyedropper); one pressed while you drag belongs to the tool. So under "TVPaint based" Alt pans the canvas even with a selection, move or shape tool in hand, and under the other presets you subtract from a selection by pressing Alt after the drag has begun ("TVPaint based" has no key for subtracting).
  ![The tool modifiers in the keyboard shortcuts window](tool-modifiers.png)
- **Pick the "1-finger drag" as you get started** — The "Getting started" window of the first launch now ends with "1-finger drag", under "Canvas touch". Pick "Touch drawing" there to draw with a finger right away, without a pen. It still starts as "Flip (frames / layers)", and can be changed later in Preferences, under "Input".
- **Try your pen as you get started** — The "Getting started" window of the first launch now has paper to draw on. Change "Pen pressure response" beside it and your next stroke shows the difference. On Windows you can pick the "Tablet service" there too: if your pen gives no pressure, try "Wintab". What you draw on the paper is gone when you close the window, and both settings can be changed later in Preferences, under "Input".
- **Told when a drawing cannot be read, and read again** — When a saved drawing cannot be read (its file was deleted, or another program is holding it), "Drawing not read" and how many stand at the foot of the canvas, and the app keeps reading again until it can. Drawing on such a drawing opens a window to choose from "Read again", "Load the last saved", "Restore from history", "Reset" and "Cancel". During an export you choose between "Read again" and "Export without it", and what was left out is told when the export ends. The preview in the export window tells you the same way.
- **Told why a movie cannot be read, too** — When the file of a movie you placed is gone, or this device cannot open it, its row's block turns red and the canvas says why. An export asks whether to read it again or go on without it. Opened in the "Viewer" panel, the movie says which format it is and what to convert it to. It used to show blank, and was exported that way, without a word.
- **Open a .anicel by double-clicking it in Windows Explorer** — With Anicel from the Microsoft Store, double-clicking a .anicel file in Explorer now opens it (in the window already open, if there is one). ARM64 PCs now get an app built for ARM64.
- **Set the colour labels' short forms and suffixes for each project** — The settings button at the top of the colour label list opens "Colour label settings". Pick a language and change the short forms of the stages and corrections, and the suffix each correction puts on file names. The timeline, the timesheet and exported file names use what you set, and pictures so named are read back under the same label. The settings can be shared as a file (.anipreset). Write several suffixes with a comma between them: all are read as the same label, and the first is used on export. In the import window, turn on "Remember the suffix" at the top of the colour label list and pick a correction, and that file name's suffix is kept.
- **"Replace Target Color" turns one color into the current one** — The "Color Edit" list has a new row, "Replace Target Color". Pick the color to change in the row's swatch and set its tolerance, and only that color becomes the current one. You see it before you apply it. "Replace Color", which changes every color, is now called "Replace All Colors".
- **An "Eyedropper" in every color window** — Every window that picks a color has an "Eyedropper" button at the top. Turn it on and press the canvas to take the color there, with the window still open. You get the color just as the canvas shows it.
- **Pick a name you have already used** — A ▾ button stands beside the fields for SE and staff names. It lists the names used in this project, the most used first, and picking one puts it in the field.

## Improved

- **"Interface scale" has a new, smaller 100%** — The old 100% was too large, so what was 80% is now 100%. A device left at 100% draws its interface smaller, and one set to another value moves to the value nearest the size it showed (80% → 100%, 70% → 90%). On a first install, a phone starts at 70% and any other device at 100%. Change it in "Preferences", under "Display".
- **The "Effects" menu laid out like After Effects** — The "Effects" menu is now three rows, "Presets", "Audio" and "Video", each opening as you hover. "Video" is sorted by After Effects' own categories and names (Blur & Sharpen, Color Correction, Keying, Text), with the plug-ins on this device at its end.
  ![Before](effects-menu-before.png)
  ![Now](effects-menu.png)
- **"Color Key" is now "Linear Color Key"** — Its name and the way it works now match After Effects' Linear Color Key. It keys out blue as soon as it is put on, and has an "Effect Opacity" in place of its "Amount". Color keys in files made with 1.0.0 open looking as they did. The other way round, opening a file saved by this version in 1.0.0 leaves only this effect unread, and the file opens read-only.
- **V for the line from the last stroke** — In every shortcut preset, "Line from the Last Stroke (hold)" moves from Z to V, so it no longer comes on by mistake while you press Ctrl+Z again and again. "Stamp", which had V, starts with no key and can be given one in the "Keyboard shortcuts" window.
- **A number for a sound's "Offset"** — Each linked sound in the "Edit SE" window now has an "Offset" field, set by dragging or typing in frames or in seconds and koma. The block on the timeline moves along while you change it. The preview where you dragged a strip of the waveform is gone.
  ![A linked sound in the "Edit SE" window](sound-offset.png)
- **The ruler's menu opens by a double click on one cell** — So that resting on the ruler no longer brings up a menu, its menu now opens by a right-click or by pressing the same cell twice (on a cell with a marker this still opens the marker). Other menus opened by a long press come up only while you stay on the cell you pressed: not when you slide onto the next one, stop after scrolling, or zoom with two fingers.
- **Cuts are pasted and duplicated just as you picked them** — Pasting or duplicating several cuts keeps the empty frames picked between and around them, linked cuts picked together stay linked even in another project, and a cut's guides come along. Before, the empty frames went and the cuts closed up, linked cuts came apart and the guides were left behind. "Convert to linked cut" now matches the original's guides, colour label, sheet and staff as well.
- **Cutting and copying a range takes everything in it** — Camera keys and transitions (O.L, F.I, F.O) inside a range are now cut and copied too, and pasted at the same spacing. A range holding keys and no drawing works, and so does one started on the camera row. Before, only Delete took them; cut and copy were dimmed or left them out.
  ![Frames 1 to 9 pasted at frame 14: the camera keys, the F.I and the drawings keep their spacing](range-paste.png)
- **The "Effects" and "Shiage" panels have buttons of their own** — In the factory layout, "Effects" and "Shiage" leave the "Onion skin" button on the right strip and stand under "Tool size" on the left strip, each as its own button, and "Stopwatch" moves to the button of "Timesheet" and "Conte Sheet". A saved layout stays as it was.
  ![From the top: "Tool size", "Effects", "Shiage"](left-rail.png)
- **"Tool library" goes narrower** — The panel can be narrowed until only the groups' pictures and the brush tips are left. The groups and the brushes give way together, and a name cut short is shown whole in its tooltip. Before, a panel narrowed about halfway had to be scrolled sideways.
  ![As it starts](library-wide.png)
  ![As narrow as it goes](library-narrow.png)
- **The left and right strips narrow to the same width** — A strip holding "Tool settings" used to stop at a set width, so the left one could not be narrowed as the app first lays it out. Every strip now goes as narrow, and settings that do not fit are scrolled sideways.
- **The bottom panel opens at a third of the window** — On the first launch, the bottom panel with the timeline used to stand up to half of the window. If you have already changed its height, it stays as you left it.
- **The two buttons of "Tool settings" at the bottom** — "Reset brush to its initial settings" and "Brush Details" leave the ⋮ menu and stand as buttons under the settings.
  ![Now](tool-settings-buttons.png)
- **Lighter drawing and playback** — The screen stalls for less time at the first stroke after the app starts, and there is less waiting as the pen lifts. Cuts whose camera zooms or moves play more lightly too. Picking a row or a frame redraws only what changed, not the whole timeline or conte panel, and entering a cut for the first time no longer stalls as long to work out its playback-ready bar.
- **Large Gaussian Blurs are faster** — The larger the blur, the longer it used to take. Large values are now worked out much faster (Surface Pro 11, a 2340×1654 canvas, a blur of 500: 0.19 s to 0.03 s).
- **The app stays usable while a large camera lens blur is worked out** — Camera Lens Blur is now worked out a little at a time, so a large radius no longer freezes the app meanwhile. The picture before it stays up until it is done.
- **Less memory while dragging an effect's value** — Dragging the value of a blur or another effect for a while used to leave a picture of every value passed in memory; now only the current value's is kept.
- **The AE Script export tells you what it left out** — What could not be carried to After Effects, such as plugins and cel numbers, and what was replaced by the nearest it has, such as a blur's "Border Type", are told with the layer's name when the export ends.
- **A window closes the moment you press outside it** — Pressing outside a window or a list of buttons closes it at once, and so does a drag begun outside. The export window opens on the tab you last had open.
- **One button to search the "Keyboard shortcuts" window by key** — Searching by key is now one button beside the search field: the key you are looking for is written on it, and pressing it lets the key go. Action names keep enough room not to fold over several lines, and the list scrolls sideways when the app's window is narrow.
- **Permission windows on iPhone, iPad and Mac in the app's six languages** — The text asking for the microphone, camera or photos now follows the device's language, in Japanese, Korean, English, French, Simplified Chinese or Traditional Chinese. It was in English only.
- **The menu at the top of a Mac's screen in the app's language, and "Anicel" alone** — It holds Preferences, Hide and Quit, in the language the app speaks. Everything else is in the app's own menus and shortcuts; to minimize or go full screen, use the window's buttons or the app's. It was in English only, with items for things the app does not do.
- **Told when a plugin needs a newer Anicel** — Installing a plugin that needs a later Anicel than this one now tells you which version it works from.
- **Android: 64-bit devices only** — From 1.0.1 the app cannot be installed on 32-bit Android devices.
- **CLIP STUDIO files open faster** — A .clip file with large pictures takes less time to open, and the screen stalls less while it does.
- **Transform drags are lighter in cuts with many layers** — While you drag a picture with "Transform", the layers that do not move are drawn once and kept. In a cut of many overlapping layers, the picture trails your hand less.
- **One preset file, .anipreset** — Exported palettes, shortcuts, company papers and effect presets are all .anipreset files now. Open one from the app or drop it there, and it joins the list of its kind. The .anipalette, .anishortcut and .anisheet files you exported before still open. Brushes stay .anibrush.
- **A single numbered picture is named as a run is** — Even on its own, B1.png comes in as frame "1" of layer "B", and A3e.png as frame "3" of layer "A" with the "Direction" label. The layer used to take the whole file name.
- **"Cut settings" in the "Cut" menu is now "Cut staff"** — The window is where you name who works on each cut, so it is called that. "Edit cut note" is gone: write a cut's memo by pressing the memo box in the "Timesheet" panel.
- **Layer clipping goes to After Effects too** — A layer with "Clip to layer below" on, exported with the AE Script, comes out in After Effects in the same shape as in the app. It used to go over uncut.
- **The "Cel Number" effect shows end, 止め and circles too** — A layer's last drawing has "end" after its number, and a cel the timesheet writes 止め (hold) on has the same word as the timesheet. A number you circled or put in a triangle is drawn with it. Only the number used to show. Nothing is drawn on a cel that is an in-between mark.
- **The timesheet's memo box is on the first page only** — The memo is written in the first page's box, and later pages have none. A memo already written on a later page moves below the first page's when the file is opened.
- **A3a, slipped in between A3 and A4, joins their layer** — A3a.png comes in as frame "3a" of layer "A". It used to come in as another layer. Pictures with the same letter on every number, such as A1a, A2a and A3a, still come in apart.
- **A folder named 原画 or 動画 sets the colour label too** — When you import pictures, a folder with "レイアウト", "原画", "動画" or "仕上げ" in its name gives them that stage's colour label, even with a folder for each cel inside it. Only "LO" and "GEN" were read before.
- **"Make independent" works on camera and effect keys** — Select keys linked by the same name and press "Make independent": only those leave the link, and keep their values. It used to work on cels alone, and a key had to have its name cleared one by one.
- **Every row of a linked cut is linked** — Direction rows, and a row's timesheet, clipping, track matte and onion skin buttons, now change together across linked cuts. You used to set them cut by cut. The eye is still each cut's own. Opening a file made in 1.0.0 links the direction rows whose name and settings (effects, blend mode and so on) are the same, and leaves the others apart. Every drawing is kept.
- **Graph handles work as in After Effects** — Pick a key and its handles appear, and you can pull one straight out of a new key. Two sides that join smoothly move together; hold Alt as you drag to move one alone, or Shift to level a handle with its key. Only eased keys used to have handles.
- **"Smooth" keys move as they do in After Effects** — A key set to "Smooth" is passed at one speed, the same before it and after it. The motion used to bend at a key where the value turns back. Work made in 1.0.0 changes slightly too: around its "Smooth" keys, and where a "Linear" side meets an "Ease" side. The values on the keys stay as they are.
- **See the paths an effect moves along on the canvas** — Stand on the header of "Transform" or of an effect on the timeline, and the canvas shows the paths of the points that move in it, with their handles. You used to have to stand on the "Position" or "Anchor Point" row. How they look is set in "Fx settings", at the bottom of the "Effects" menu; it used to share the camera row's button.
- **Grab the box on the canvas with any tool in hand** — Standing on an effect's or the camera's row on the timeline, drag inside the box to move it and outside to turn it, even with the "Select" tool. Dragging with "Select" used to draw a selection there.
- **Switch attached layers by their own buttons** — Press the arrow on an attached row to turn it between "Attached (synced)" and "Attached (free)", and press a free one's icon to change its layer kind. The arrow used to be only a sign, and the icon only picked the row.
- **Pull a block's front edge over the blocks before it** — A block it reaches into is shortened from its end, and one it covers whole is removed. It used to go no further once the block in front was down to one frame.
- **Draw straight onto an imported picture** — "Rasterize" now starts on when you import pictures, PSDs and PDFs. It used to start off, and a picture had to be rasterized before you could draw on it. Movies still start with it off.
- **Many pictures import faster** — Opening a folder of many pictures or a long numbered sequence takes less time, from the import window coming up to the last picture coming in. Once the window is up, it answers right away.
- **Type straight into the windows that ask for a number** — In the windows for a cut's length, an exposure's length, a start number, or the size of the canvas or the camera, a digit goes straight into the first field. Enter moves to the next field, and from the last one it applies. You used to press the pencil button first.
- **"Auto-create Frames" and "Auto-add In-between Marks" moved into the "Frame" list** — They were buttons on the timeline, and are now in the list that opens when you press "Frame".

## Fixed

- Drawing on a saved drawing that cannot be read for a moment no longer loses the original. It used to be read as empty and the first stroke laid over nothing, and the original was gone.
- An undo that puts back several drawings now stops before it starts, and says so, when one of them cannot be read. It used to put back only half, or leave an empty drawing.
- On Windows, TIFF pictures can now be imported, viewed and used as a brush tip. None of them would open.
- On Android, a movie kept inside the project file now shows its picture. It used to show blank. Very small movies (such as 64×48) open too.
- On Android tablets, the canvas no longer goes out on a frame with many onion skins on. Too much work was handed to the GPU at once; it is now split up.
- On Android, an effect plugin the device cannot build no longer takes the canvas down with it. You are told why it cannot be used.
- "Fill" now reads a drawing with a plugin on it just as the screen shows it. It read the drawing as it was before the plugin, and stopped somewhere other than the lines you see.
- Strokes drawn one after another on a frame with a slow plugin now appear as you go on. None of them showed until your hand stopped.
- On Galaxy Tab, wide blurs and large brushes with a picture tip now come out the same every time. Some pixels used to change a little each time they were drawn again.
- Looping a cut with a long movie on it no longer slows down. Frames used to drop after about 20 seconds.
- The view stays put when your palm or a finger touches the screen while you draw with a pen. It could slide, or turn to another frame, in the middle of a stroke.
- The playhead and the picture on the canvas now change together as you move between frames and during playback. In the Timeline and Conte panels, the playhead could be ahead of the picture for a moment.
- On Windows, the window no longer freezes for a moment when a video (MP4) export begins. It stood still for 0.1 to 0.3 seconds while the encoder started.
- Playback now runs with a timesheet, conte sheet or viewer laid on the floor. The play button lit up, but playback stood on its first frame.
- On a frame where you made a drawing and linked it, the rows below now show the right picture at once. The frame before used to stay on screen, and only where you drew a stroke changed.
- Pasting a key now puts just that key on its frame and moves none after it. The keys after it used to be pushed back.
  ![Before: pasted at frame 5, the later keys are pushed back](key-paste-before.png)
  ![Now: only a key at frame 5](key-paste.png)
- Pulling a handle hard in the graph of the camera's "Scale" no longer stops the canvas or an export. A scale that went under zero turned the canvas gray and broke the export off partway; it now stops at the smallest value. Files saved in that state open as they are.
- "Swap the reference" and "Refresh from file" on a reference row now apply to every linked row and undo in one step. Only the row you picked pointed at the new file, and a refresh brought the old picture back.
- Turning an image row into an animation row (or back) now turns its attached layers with it. They used to keep the old icon and kind.
- Moving to another frame by the ruler while typing text no longer confuses undo: the text is undone on the frame it was typed on. It used to be undone while you stood on the frame you had moved to.
- What you confirm in the "Edit SE" window is now undone in one step. Each sound used to take one more.
- Rows you picked stay picked after a menu opened by a right-click or a pen's long press is closed. The selection used to be dropped.
- Pressing a cell of the conte sheet now stands you on that cell's own frame. In a cut joined by an O.L you used to land that much too early.
- On the conte sheet, the picture of a cut whose camera moves now fits into the room left. It used to take one row more than it needed and go to the next page. When a wide picture covers most of the "ACTION" column, the words now move below it.
- When a line carries on into a cut where its mark (such as OFF) changes, the conte sheet now closes the line and writes the speaker and the mark again. The mark was missing from the part carried on.
- The letters of a long SE block now always stand on a whole koma. They used to fall between two, so they vanished at a cut's edge or crossed a line of the paper.
- With the onion skin placed "On top", its ghosts now lie over SE name tags too. The tags used to cover them.
- Stepping to the previous or next block now works on the conte panel's "ACTION" row too. Nothing happened before; the playhead and the end line also no longer cross the empty space above that row.
- Dragging with the pen or mouse held down no longer brings up tooltips along the way. Every cell you passed used to show its own.
- Holding a finger or pen on a button, bar or dimmed cell now shows its tooltip. The slightest tremble used to stop it.
- The message saying why a stroke cannot be drawn now stands above the pointer. It stood below and to the right, under the hand holding the pen.
- On Windows, pressing a button that opens a file window with the pen no longer makes the system beep. It beeped each time the window came up.
- In the export window, Enter now presses the button that has the focus. Nothing happened before.
- Pressing Enter with a name left empty now keeps the window open and the cursor in the field. The "Instruction" window also no longer throws away a nameless mark without a word.
- Holding Shift in the "Keyboard shortcuts" window no longer makes it lag. The whole window was drawn again and again while a key was held.
- The first brush groups, palette and new project are now named in the language you pick on the first launch. They used to stay in the device's language.
- Previews and sheets keep their size when there is only one picture or one page. The bar below used to come and go as you moved through the export window's list or as a conte or timesheet grew a page.
- On tablets, the debug window no longer covers the top strip's buttons. "Project" and "Settings" could not be pressed. In the errors and file places it lists, your user folder's name is now written as ~, so a screenshot you send does not show it.
- In a file saved with a folder or the camera row picked, "Free Transform" and the commands that clear or paste pixels work as soon as it opens. They did nothing until a row with drawings had been picked once.
- A blur on a folder now spreads past the edge of the paper. It used to be cut straight at that edge, and even within the paper when the folder was inside another folder with an effect.
- A layer with a Camera Lens Blur can be moved or turned and still use a folder with an effect as its blur map. That frame used not to be drawn.
- Where the onion skin drawings after the current one overlap, the nearer now lies on top. The farther one did.
- A project recovered from an interrupted save is no longer asked about once you have saved it. The "Project not saved" window used to come up at every launch even after that.
- The sound of an MP4 exported on Windows now lines up with the picture in After Effects. It played about 0.02 seconds early.
- A row handed over by the AE Script now has the same opacity as in the app. A 50% row came out at 25% in After Effects.
- On Android, a video export now runs to the end even while the device is busy. It failed partway as soon as the encoder fell a little behind.
- The sound of a video exported on Android now lines up with its picture. It played slightly late.
- The names in "Preferences" can be read on a phone held upright. They used to break every few letters.
- Rasterizing or merging a layer that reads a blur map, or baking its effects, keeps the picture as it was shown. It came out different where the map was a folder or stood in a folder that moves, and merging left the map out.
- Holding Alt for the Eyedropper leaves an open "Transform" box as it is. Pressing Alt used to apply the transform at once, so Esc could no longer cancel it, and so did switching windows with Alt+Tab.
- When a device fails to draw a piece of the picture just after the pen is lifted, that piece is drawn again. On rare occasions another picture could stay in its place and be saved.
- On Windows, Cancel now works at once while a video export runs through frames of the same picture. It used to go on to the end.
- After a cancelled video export, you are told that the part made was kept only when it was. It used to say so even when nothing was left.
- The bottom panel no longer jumps the first time you drag its height. In a very tall or a short window it went to another height as soon as you pulled it.
- On Windows, an MP4 written by a screen recorder or a streaming program now shows its picture at any frame. It used to stop when you went to the middle.
- On Windows, some MP4s were read with fewer or more frames than they have, their pictures two frames off. They are now read as they are.
- A floating window, such as "Brush Details", now stays under the cursor as you drag it. It used to move less than the cursor, and heavily.
- A layer moved far by its "Transform" on the timeline can be drawn on wherever its picture shows. At some canvas zooms the pen used to leave no line there.
- The letters of an SE line that runs on into the next cut are no longer cut in two at the edge. A letter on the edge now stands in one of the cuts, and on the timesheet none is cut at the end of a column or page. Such a letter used to be readable on neither side.
- A new frame can be put in the middle of a block on a direction layer too. The "New Frame" button did nothing inside such a block; it now divides it there, as on any other layer.
- Pictures numbered with zeros in front, such as A0001.png, come in as frame "1". The frame used to be named "0001". A timesheet brought in with them finds the picture whether it writes the cel as 1 or as A0001.
- Numbered pictures brought in together from different folders stay apart, each folder on its own. The 2.png of folder A used to follow the 1.png of folder B.
- When numbered pictures are imported, one that differs only slightly from the one before it comes in too. It could be taken for the same picture, and the one before was held longer in its place.
- A layer with "Clip to layer below" on, exported as a cel apart from the layer below, came out empty. It now comes out as drawn.
- Layers in "Add", "Add (Glow)" and "Glow Dodge" exported with the AE Script now have the same colors in After Effects as in the app. They differed where the picture is semi-transparent.
- In the "Conte" panel, the markers on blocks keep their size when an SE or transition row is shown large. They used to grow with the row.
- "Fit again…" and "Export…" work on "My papers" in the "Sheet format" window. Nothing used to happen when you chose them.
- TGA pictures saved from the top down, as Blender's default TGA is, come in the right way up. They used to come in upside down, in the viewer and as brush tips too.
- Pictures on a CLIP STUDIO file's light table no longer cover the canvas. They used to come in as ordinary layers; they are now left out, and you are told how many.
- A recording begun past the end of the last cut is placed where you began it. It used to be thrown away once you finished. With "Loop" off, a recording also runs on past the end.
- Waveforms on the timeline line up with the frames their sound plays on. They used to rise a little before it, and at some zooms stood up to five frames off.
- SE blocks past the end of the cut show properly when you enlarge the window or zoom the timeline out. They used to come up blank, with no name and no waveform.
- Undoing from another frame takes you back to the effect's row you edited. It used to go to the layer's row, and the box on the canvas disappeared.
- Changing an effect on the conte panel's "V" row shows on the canvas as you drag. It used to change only when you let go.
- The "Eyedropper" takes the color you see, with the "V" row's effects on it. It used to take the color from before those effects.
- Moving to another frame after playing a range changes the picture at once. The picture the playback ended on could stay up.
- A graph handle pulled far and let go can be held again. It used to stay outside the graph, where only an undo brought it back.
- Turning the wheel over the zoom number of the timeline or the conte panel changes the zoom. It used to do nothing.
- When several files are imported at once, those set to "New layer" go into the current cut. They used to go into a new cut made by a file before them.
- Bringing pictures or pasting a row into a linked cut gives the cuts linked with it the row and its pictures, with no timing. The timing used to go in too, on top of what those cuts had drawn.
- Turning a row off and on again in the export window's cel list keeps the blocks you had turned off. They all used to come back on.
- Free attached layers exported with the AE Script keep their own timing in After Effects. Drawings that changed while the base cel was held used to be missing.
- Directions and camera work laid over the cels in the "Cels · Timesheet" tab stay out of the AE Script's pictures. They used to be drawn into them.
