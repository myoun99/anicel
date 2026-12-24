## What's new in this version

## New

- **Glow** — Makes the bright parts of a picture shine and spread into what is around them. Add "Glow" from the "Effects" menu › "Video" › "Stylize". Set how bright a part has to be to shine ("Glow Threshold"), how far it spreads ("Glow Radius") and how strong it is ("Glow Intensity"), or tint it in two colors with "A & B Colors". It is made to match the Glow in After Effects, and carries over as it is when you export with the AE script.
- **Folders come in as bundles** — Each folder you open stands in the import window as one bundle, and the pictures, sounds and timesheets in it go into the cut whose number is in the folder's name. If there is no such cut, one is made. For each bundle you can correct the cut number, or send it to a folder in the current cut, a new project or the media pool instead. You can also make an "Empty bundle" and drag rows into it. On Windows, macOS and Linux you can open several folders at once.

## Improved

- **Blurs are faster** — On a picture drawn on only part of the frame, "Gaussian Blur" and "Directional Blur" are drawn about two to three times as fast. "Directional Blur" is that much faster on a picture that fills the frame, too.
- **Numbered pictures import faster** — Each file used to be read twice. Now it is read once, and TGA files are decoded faster (Surface Pro 11, 83 TGA files of 15 MB each: 7 s to 2 s). PNG files come in about 1.2 to 1.8 times as fast, too.
- **Pictures the timesheet does not name are pointed out** — When you bring in a timesheet, a picture with no cel on it is placed on no frame. It used to happen without a word. Now you are told how many there are and on which layer. The pictures stay in their layers.

## Fixed

- Pictures of different sizes brought in with a timesheet now all go into their own cels on it. Only those of the first size did, and the rest stood on rows of their own.
- On Windows, when the graphics device stops and you press "Save and restart", the restarted app comes up in front. It hid behind other windows and looked as if it had closed.
- A project with an effect plug-in that never finishes its work now opens without a long stall. It used to stall about a second for every frame under that effect.
