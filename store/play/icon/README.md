# App icon for Google Play (512 x 512)

Put the real icon here as **`icon_512.png`** when the icon job delivers it:
- 512 x 512 px, PNG, 32-bit with alpha allowed, up to 1 MB (Play rule);
- Play adds the rounded corners and shadow itself: give a full square.

Not created yet on purpose (the icon job makes it). When it is here, run `tools/store/make_screenshots.ps1` again:
the feature graphics then use the real icon instead of the drawn placeholder (the script also reads
`assets/brand/icon_full.svg` if that exists first).

Play Console: **Grow users > Store presence > Main store listing > Graphics > App icon** > upload `icon_512.png`.
