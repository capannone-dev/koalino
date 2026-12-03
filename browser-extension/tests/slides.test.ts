/**
 * Specifies slide capture from a screen share: cropping a frame to the slide, and keeping a
 * frame once the content changed and then held still, ignoring a laser pointer, animations and
 * videos inside a slide, and slides shown again (#222).
 */
import { describe, expect, it } from "vitest";
import { RgbaImage, SlideChangeDetector, findSlideBox, signatureOf } from "../src/lib/slides";

/** A frame filled with one grey level. */
function frame(width: number, height: number, level: number): RgbaImage {
  const data = new Uint8ClampedArray(width * height * 4);
  for (let index = 0; index < width * height; index += 1) {
    data.set([level, level, level, 255], index * 4);
  }
  return { width, height, data };
}

/** Paints a rectangle in `image`. */
function paint(
  image: RgbaImage,
  box: { left: number; top: number; right: number; bottom: number },
  rgb: [number, number, number],
): void {
  for (let y = box.top; y < box.bottom; y += 1) {
    for (let x = box.left; x < box.right; x += 1) {
      image.data.set([...rgb, 255], (y * image.width + x) * 4);
    }
  }
}

/** A shared window: a title bar, a dark letterbox and a 16:9 slide with a blue bottom bar. */
function sharedWindow(): RgbaImage {
  const image = frame(400, 300, 33);
  paint(image, { left: 0, top: 0, right: 400, bottom: 30 }, [240, 240, 240]);
  paint(image, { left: 60, top: 80, right: 380, bottom: 260 }, [255, 255, 255]);
  paint(image, { left: 60, top: 248, right: 380, bottom: 260 }, [30, 70, 120]);
  paint(image, { left: 90, top: 100, right: 250, bottom: 120 }, [20, 60, 110]);
  return image;
}

describe("findSlideBox", () => {
  it("finds the slide inside a letterboxed window, including a dark bottom bar", () => {
    expect(findSlideBox(sharedWindow())).toEqual({ left: 60, top: 80, right: 380, bottom: 260 });
  });

  it("returns null when the slide fills the frame", () => {
    const fullScreen = frame(320, 180, 255);
    paint(fullScreen, { left: 20, top: 20, right: 200, bottom: 40 }, [0, 0, 0]);
    expect(findSlideBox(fullScreen)).toBeNull();
  });
});

/**
 * A 640×360 shared window with one text slide, modelled on the #102 live test: same layout on
 * every slide, only the title and bullet lengths differ. `textWidths` are the title and bullet
 * widths in pixels; `pointer` is the mouse pointer's top-left corner.
 */
function textSlide(textWidths: number[], pointer?: { x: number; y: number }): RgbaImage {
  const image = frame(640, 360, 33);
  paint(image, { left: 0, top: 0, right: 640, bottom: 30 }, [240, 240, 240]);
  paint(image, { left: 100, top: 60, right: 540, bottom: 308 }, [255, 255, 255]);
  paint(image, { left: 100, top: 296, right: 540, bottom: 308 }, [30, 70, 120]);
  textWidths.forEach((width, line) => {
    const top = line === 0 ? 80 : 104 + line * 18;
    paint(image, { left: 125, top, right: 125 + width, bottom: top + (line === 0 ? 14 : 8) }, [20, 40, 70]);
  });
  if (pointer) paint(image, { left: pointer.x, top: pointer.y, right: pointer.x + 8, bottom: pointer.y + 13 }, [0, 0, 0]);
  return image;
}

describe("SlideChangeDetector", () => {
  it("keeps a slide whose layout matches the last one and only its text changed", () => {
    const detector = new SlideChangeDetector();
    const first = signatureOf(textSlide([200, 100, 115, 140]));
    const third = signatureOf(textSlide([150, 95, 100, 105]));
    detector.offer(first);
    expect(detector.offer(first)).toBe(true);
    detector.offer(third);
    expect(detector.offer(third)).toBe(true);
  });

  it("does not keep the same slide again when only the pointer moved", () => {
    const detector = new SlideChangeDetector();
    const words = [200, 100, 115, 140];
    detector.offer(signatureOf(textSlide(words, { x: 300, y: 200 })));
    expect(detector.offer(signatureOf(textSlide(words, { x: 300, y: 200 })))).toBe(true);
    detector.offer(signatureOf(textSlide(words, { x: 420, y: 240 })));
    expect(detector.offer(signatureOf(textSlide(words, { x: 420, y: 240 })))).toBe(false);
  });

  it("keeps the first frame once it holds still, then each changed and settled frame", () => {
    const detector = new SlideChangeDetector();
    const first = signatureOf(sharedWindow());
    const changed = sharedWindow();
    paint(changed, { left: 90, top: 140, right: 360, bottom: 230 }, [0, 0, 0]);
    const second = signatureOf(changed);

    expect(detector.offer(first)).toBe(false);
    expect(detector.offer(first)).toBe(true);
    expect(detector.offer(first)).toBe(false);
    expect(detector.offer(second)).toBe(false);
    expect(detector.offer(second)).toBe(true);
    expect(detector.offer(second)).toBe(false);
  });

  it("does not keep a frame while it is still moving", () => {
    const detector = new SlideChangeDetector();
    const levels = [0, 60, 120, 180, 240];
    const kept = levels.map((level) => detector.offer(signatureOf(frame(64, 36, level))));
    expect(kept.every((wasKept) => !wasKept)).toBe(true);
  });

  it("does not keep the slide again while a laser dot wanders over it (#222)", () => {
    const detector = new SlideChangeDetector();
    const words = [200, 100, 115, 140];
    const withDot = (x: number, y: number) => {
      const image = textSlide(words);
      paint(image, { left: x, top: y, right: x + 14, bottom: y + 14 }, [230, 30, 30]);
      return signatureOf(image);
    };
    const kept: boolean[] = [];
    for (const [x, y] of [[150, 90], [150, 90], [300, 140], [300, 140], [420, 200], [420, 200], [200, 260], [200, 260]]) {
      kept.push(detector.offer(withDot(x ?? 0, y ?? 0)));
    }
    expect(kept.filter(Boolean)).toHaveLength(1);
  });

  it("keeps a slide with a looping animation once (#222)", () => {
    const detector = new SlideChangeDetector();
    const frames = [0, 1, 2].map((phase) => {
      const image = textSlide([200, 100, 115, 140]);
      // A figure in the slide's lower right that changes every sample, like a GIF or a video.
      paint(image, { left: 380, top: 160, right: 520, bottom: 280 }, [255, 255, 255]);
      paint(image, { left: 380 + phase * 45, top: 160, right: 425 + phase * 45, bottom: 280 }, [40, 120, 200]);
      return signatureOf(image);
    });
    const kept = Array.from({ length: 12 }, (_, sample) => detector.offer(frames[sample % 3] ?? frames[0]!));
    expect(kept.filter(Boolean)).toHaveLength(1);
  });

  it("still keeps each new bullet line of a build, and a new slide after an animated one (#222)", () => {
    const detector = new SlideChangeDetector();
    const twoBullets = signatureOf(textSlide([200, 100, 115]));
    const threeBullets = signatureOf(textSlide([200, 100, 115, 140]));
    const otherSlide = signatureOf(textSlide([150, 260, 90, 200]));
    const kept = [twoBullets, twoBullets, threeBullets, threeBullets, otherSlide, otherSlide].map((signature) =>
      detector.offer(signature),
    );
    expect(kept).toEqual([false, true, false, true, false, true]);
  });

  it("keeps a slide reached through a transition caught halfway (#222)", () => {
    const detector = new SlideChangeDetector();
    const first = textSlide([200, 100, 115, 140]);
    const second = textSlide([120, 220, 60, 180]);
    const halfway: RgbaImage = {
      width: first.width,
      height: first.height,
      data: first.data.map((value, index) => Math.round((value + (second.data[index] ?? 0)) / 2)),
    };
    const kept = [first, first, halfway, second, second].map((image) => detector.offer(signatureOf(image)));
    expect(kept).toEqual([false, true, false, false, true]);
  });

  it("does not keep a slide shown again soon after (#222)", () => {
    const detector = new SlideChangeDetector();
    const first = signatureOf(textSlide([200, 100, 115, 140]));
    const second = signatureOf(textSlide([150, 260, 90, 200]));
    const kept = [first, first, second, second, first, first].map((signature) => detector.offer(signature));
    expect(kept).toEqual([false, true, false, true, false, false]);
  });
});
