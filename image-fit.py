#!/usr/bin/env python3
"""agent-image-fit: smaller pictures for the model (decision 63). A picture costs one token per 28x28 pixels.
Hook (no arguments): PostToolUse on Read. A picture over AGENT_IMAGE_MAX_TOK (1300; 0 = off) is shrunk inside the tool result to
about that size, never below 60% of its width, so small text stays readable. The file does not change. Any problem: the picture
stays as it is (fails open). Browser tools are left alone: their clicks use the pixels of the picture.
agent-image-fit crop IN X Y W H OUT: cut one part in full detail (up to 1280x700 stays under the limit)."""
import base64
import io
import json
import math
import os
import sys

LIMIT, FLOOR, WORTH = 1300, 0.6, 1.15   # WORTH: leave a picture alone when it is less than 15% over the limit


def cost(w, h):
    return math.ceil(w / 28) * math.ceil(h / 28)


def size_for(w, h, limit):
    """The largest size with the same shape that fits the limit, or the floor."""
    s = 1.0
    while s > FLOOR and cost(round(w * s), round(h * s)) > limit:
        s -= 0.005
    s = max(s, FLOOR)
    return max(1, round(w * s)), max(1, round(h * s))


def fit(hook, limit):
    """The hook answer with the smaller picture, or None to leave it alone."""
    res = hook.get("tool_response")
    if hook.get("tool_name") != "Read" or not isinstance(res, dict) or res.get("type") != "image" or limit <= 0:
        return None
    from PIL import Image
    f = res["file"]
    im = Image.open(io.BytesIO(base64.b64decode(f["base64"])))
    w, h = im.size
    if cost(w, h) <= limit * WORTH or getattr(im, "is_animated", False):
        return None
    nw, nh = size_for(w, h, limit)
    if im.mode in ("RGBA", "LA", "P"):   # JPEG has no transparency: show it on white
        im = im.convert("RGBA")
        white = Image.new("RGBA", im.size, "white")
        im = Image.alpha_composite(white, im)
    out = io.BytesIO()
    im.convert("RGB").resize((nw, nh), Image.LANCZOS).save(out, "JPEG", quality=88, subsampling=0)
    dims = dict(f.get("dimensions") or {}, displayWidth=nw, displayHeight=nh)
    ow, oh = dims.get("originalWidth", w), dims.get("originalHeight", h)
    new = dict(res, file=dict(f, base64=base64.b64encode(out.getvalue()).decode(), type="image/jpeg", dimensions=dims))
    note = (f"Picture shown at {nw}x{nh}, the file is {ow}x{oh} (saves about {cost(w, h) - cost(nw, nh)} tokens). "
            f"Need detail: agent-image-fit crop IN X Y W H OUT (file pixels, up to 1280x700), then read OUT.")
    return {"hookSpecificOutput": {"hookEventName": "PostToolUse", "updatedToolOutput": new, "additionalContext": note}}


def crop(src, x, y, w, h, dst):
    from PIL import Image
    im = Image.open(src)
    x, y, w, h = (int(v) for v in (x, y, w, h))
    box = (max(0, x), max(0, y), min(im.width, x + w), min(im.height, y + h))
    if box[0] >= box[2] or box[1] >= box[3]:
        sys.exit(f"agent-image-fit: that part is outside the picture ({im.width}x{im.height})")
    im.crop(box).save(dst)
    print(f"{dst}: {box[2] - box[0]}x{box[3] - box[1]}")


def main():
    if len(sys.argv) > 1:
        if sys.argv[1] != "crop" or len(sys.argv) != 8:
            sys.exit(__doc__)
        return crop(*sys.argv[2:])
    try:
        ans = fit(json.load(sys.stdin), int(os.environ.get("AGENT_IMAGE_MAX_TOK") or LIMIT))
        if ans:
            print(json.dumps(ans))
    except Exception:   # a picture is never worth a broken Read
        pass


if __name__ == "__main__":
    main()
