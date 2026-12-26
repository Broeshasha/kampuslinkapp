// Is this a clean JPEG? Checked again on the server because a changed app could skip the phone's own steps:
// real JPEG, at most 1280 px, and no EXIF / GPS / XMP / comment block (a photo must never tell where it was taken).

/** {ok, width, height} or {ok: false, why}. bytes = Uint8Array. */
export function checkJpeg(bytes, maxSide = 1280) {
  const b = bytes;
  if (b.length < 100 || b[0] !== 0xff || b[1] !== 0xd8) return { ok: false, why: 'not_jpeg' };
  if (b[b.length - 2] !== 0xff || b[b.length - 1] !== 0xd9) return { ok: false, why: 'cut' };
  let i = 2;
  let size = null;
  while (i + 4 <= b.length) {
    if (b[i] !== 0xff) return { ok: false, why: 'not_jpeg' };
    const m = b[i + 1];
    if (m === 0xff) { i++; continue; }                                    // fill byte
    const len = (b[i + 2] << 8) | b[i + 3];
    if (len < 2 || i + 2 + len > b.length) return { ok: false, why: 'not_jpeg' };
    // APP0 (JFIF), APP2 (colour profile) and APP14 (Adobe) are harmless; every other APPn or a comment is refused
    if (m === 0xfe || (m >= 0xe1 && m <= 0xef && m !== 0xe2 && m !== 0xee)) return { ok: false, why: 'metadata' };
    if (m >= 0xc0 && m <= 0xcf && m !== 0xc4 && m !== 0xc8 && m !== 0xcc) {
      if (len < 8) return { ok: false, why: 'not_jpeg' };
      size = { height: (b[i + 5] << 8) | b[i + 6], width: (b[i + 7] << 8) | b[i + 8] };
    }
    if (m === 0xda) break;                                               // the picture itself starts here
    i += 2 + len;
  }
  if (!size || !size.width || !size.height) return { ok: false, why: 'not_jpeg' };
  if (size.width > maxSide || size.height > maxSide) return { ok: false, why: 'too_big' };
  return { ok: true, ...size };
}
