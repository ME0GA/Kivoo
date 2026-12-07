# Credits

## Tile art

The tile icons are 3D renders from Microsoft's Fluent Emoji set.

- Source: https://github.com/microsoft/fluentui-emoji
- Files: `assets/<Name>/3D/<name>_3d.png` in that repository, copied into
  `assets/tile_icons/` as `<category>__<name>.png`.
- Licence: MIT. Copyright (c) Microsoft Corporation.
- Attribution: the MIT notice below travels with the art.

```
MIT License

Copyright (c) Microsoft Corporation.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Pool table textures (`assets/pool/`)

All generated for Kivoo. No Miniclip art, no scraped photos, nothing
taken from the reference videos.

| File | What it is | Source |
| --- | --- | --- |
| `table_rail_ornate.png` | Carved copper scrollwork band, seamless horizontally | Generated procedurally (procedural scroll geometry + emboss) |
| `table_cloth_tan.png` | Tan billiard cloth weave | Generated: luminance base from ambientCG `Fabric` (CC0), colour ramp applied |
| `table_cushion_olive.png` | Olive cushion cloth | Generated: same CC0 base, separate colour ramp |
| `table_pocket_bronze.png` | Dark bronze pocket rim | Generated: luminance base from ambientCG `Fabric` leather set (CC0) |

ambientCG textures are CC0 (public domain, no attribution required);
credited here anyway so the provenance is on record:
https://ambientcg.com

Everything else in the table (frame geometry, cushions, pockets, gold
sights, lighting) is drawn in code.
