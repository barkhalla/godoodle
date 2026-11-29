<p align="center">
  <img src="branding/godoodle-logo.png" width="96" alt="Godoodle logo">
</p>

<h1 align="center">Godoodle</h1>
<p align="center">Godot 4.6 and 4.7. MIT license</p>

Draw and animate sprites inside the Godot editor. Godoodle adds a **Godoodle** tab next to 2D, 3D
and Script. What you draw is saved as a PNG sheet and a `SpriteFrames` resource, so it plays in any
`AnimatedSprite2D` or `AnimatedSprite3D` and needs nothing from the addon at runtime.

<img src="examples/talk_bubble/in-the-editor.gif" width="720" alt="The Godoodle tab inside the Godot editor, turning a talk bubble into a four-frame animation">

## Install

1. Copy `addons/godoodle` into your project's `addons` folder.
2. Enable **Godoodle** in Project > Project Settings > Plugins.

## Use

1. Pick a frame size, press **New** and draw. Picking another size later resizes every frame
   around its middle.
2. Add frames with **New frame** or **Duplicate**. **Onion skin** shows the previous frame.
3. **Save** writes `<name>.png` and `<name>.tres` to `res://assets/doodles`.
4. **Save and add to scene** also adds an animated sprite to the open scene, under the selected
   node. Under a 3D node it adds a cutout that faces the camera and casts a shadow.

Saving again updates every sprite that uses the doodle, in open scenes too.

To edit a doodle later, select its sprite or its `.tres` file and press **Edit in Godoodle** at the
top of the Inspector. **Open…** loads any `SpriteFrames`; one that Godoodle did not write is opened
as a copy.

### Drawing

| Tool        | Key | Notes                                               |
| ----------- | --- | --------------------------------------------------- |
| Brush       | `B` | Size 1 to 32.                                       |
| Eraser      | `E` | The right mouse button erases with any tool.        |
| Fill        | `G` |                                                     |
| Pick colour | `I` | Alt-click picks a colour with any tool.             |
| Select      | `M` | Drag a box, then drag inside it to move the pixels. |

**Smooth lines** switches a doodle from hard pixels to soft-edged, steadied lines. It suits frames
of 128 px and larger, and sprites added to a scene then use linear filtering.

**Pen pressure** makes a tablet pen draw wider when pressed harder.

**Palette…** swaps the colour swatches for your game's palette. It reads the files
[Lospec](https://lospec.com/palette-list) offers: `.hex`, `.gpl`, `.pal`, Paint.NET `.txt` and the
PNG images. A file from outside the project is copied to `palettes` in the save folder, so the
whole team gets the same colours. **Default** goes back to the built-in ones. To try it, load
`examples/palettes/comfy52.hex`, the palette of _The Runic Edda_.

### Keys

These work when the canvas has focus.

| Key                                | Action                                                           |
| ---------------------------------- | ---------------------------------------------------------------- |
| `Ctrl/Cmd+Z`, with `Shift` to redo | Undo, redo                                                       |
| `Ctrl/Cmd+C`, `X`, `V`             | Copy, cut, paste. With no selection, copy takes the whole frame. |
| `Ctrl/Cmd+A`                       | Select the whole frame                                           |
| `Delete`                           | Clear the selection                                              |
| `Esc`                              | Drop the selection                                               |
| Left, Right                        | Previous, next frame                                             |
| `+`, `-`                           | Zoom                                                             |

Mouse wheel or pinch zooms. Middle-drag, Space-drag or a two-finger scroll pans. **Fit** shows the
whole frame again.

### Animations

A doodle can hold several animations, such as `idle` and `walk`. Each has its own name, FPS and
loop setting, and they are saved as the animations of one `SpriteFrames`. **Frame hold** makes the
selected frames stay longer than the others.

In the timeline, Shift-click selects a range of frames and Ctrl/Cmd-click adds or removes one.
**Duplicate**, **Delete**, `<` and `>` then act on all of them, and dragging a frame moves the
selection to where you drop it. **To new animation** moves the selected frames into an animation of
their own, which is how you split a long strip into `idle`, `walk` and so on.

### Import and export

- **Import…** starts a doodle from a PNG. Give the number of frames across and down to slice a sheet.
  Tick **Each row is an animation** for sheets laid out that way; otherwise all frames come in as
  one animation that you can split in the timeline. Empty cells at the end are skipped.
- **Export GIF…** writes the current animation as an animated GIF, scaled up so small doodles are
  easy to see. GIF has 256 colours and no soft transparency, so smooth doodles lose a little.

## Example

The video at the top is the talk bubble from our game _The Runic Edda_, made into an animation: import it, duplicate it three
times, pick the bubble's colour and fill over the dots each frame should not show yet, then slow it
down and hold the last frame. The result is in `examples/talk_bubble`; open `talk_bubble.tres` with
**Open…** to look at it.

## Settings

Project Settings > Godoodle > Save Folder sets where new doodles are saved, and Palette holds the
palette file that **Palette…** picked.

## Exporting your game

The addon is an editor tool and your game does not need it. To leave it out of builds, add
`addons/godoodle/*` to **Filters to exclude files** in each export preset.

## Limits

- One layer per frame. Moving a selection leaves a transparent hole.
- Up to 256 frames per animation and 32 animations per doodle. The whole doodle is saved as one
  sheet, which can be at most 16384 px on a side.
- A doodle that was never saved, in a save folder that does not exist yet, may not be written if
  you choose Save in the editor's quit dialog. Press **Save** once first.

## Credits

`branding/godoodle-logo-godot.svg` includes the Godot Engine logo by Andrea Calabró, used under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Godoodle is not affiliated with or
endorsed by the Godot Foundation.

The talk bubble in `examples/talk_bubble` is from _The Runic Edda_ by Barkhalla Studios. It is not
covered by the MIT license: use it to try Godoodle, not in your own games.

The palette in `examples/palettes` is [comfy52](https://lospec.com/palette-list/comfy52) by bess, from Lospec.

## Contributing

Pull requests are welcome, and code written with AI tools is fine. Generative AI art is not.
See [CONTRIBUTING.md](CONTRIBUTING.md).

## Develop

This repository is a small Godot project with the addon enabled.

```sh
godot --headless --path . --import
godot --headless --path . res://tests/test.tscn    # prints "GODOODLE: OK"
```

The rules live in `addons/godoodle/document.gd`, which uses no nodes, so the tests run headless.
