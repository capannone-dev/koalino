/**
 * Specifies slide capture from a screen share: cropping a frame to the slide, and keeping a
 * frame once the content changed and then held still, ignoring a laser pointer, animations and
 * videos inside a slide, and slides shown again (#222).
 */
import { describe, expect, it } from "vitest";
import {
  RgbaImage,
  SlideChangeDetector,
  SlideDecision,
  findSlideBox,
  slideSignatureOf,
} from "../src/lib/slides";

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

/** The detector's signature of a frame, read inside its slide like the page hook does. */
function signature(image: RgbaImage): Float32Array {
  return slideSignatureOf(image, findSlideBox(image));
}

/** Offers each frame once, one sample a second, and returns the detector's decisions. */
function offerAll(detector: SlideChangeDetector, frames: Float32Array[]): SlideDecision[] {
  return frames.map((frameSignature) => detector.offer(frameSignature));
}

/** A text slide with a picture area on the right whose content is drawn by `drawPicture`. */
function slideWithPicture(drawPicture: (image: RgbaImage) => void): RgbaImage {
  const image = textSlide([200, 100, 115, 140]);
  paint(image, { left: 360, top: 130, right: 520, bottom: 280 }, [255, 255, 255]);
  drawPicture(image);
  return image;
}

describe("slideSignatureOf", () => {
  it("reads the slide, so changes in the presenting app around it do not count (#222)", () => {
    const first = textSlide([200, 100, 115, 140]);
    const second = textSlide([200, 100, 115, 140]);
    // The app's toolbar above the slide changed, e.g. a clock or a notification.
    paint(second, { left: 0, top: 0, right: 640, bottom: 30 }, [90, 90, 90]);
    expect(signature(second)).toEqual(signature(first));
  });

  it("tells two slides apart by their titles (#222)", () => {
    const first = signature(textSlide([200, 100, 115, 140]));
    const second = signature(textSlide([260, 100, 115, 140]));
    expect(second).not.toEqual(first);
  });
});

describe("SlideChangeDetector", () => {
  it("keeps a new slide whose layout matches the last one and only its text changed", () => {
    const detector = new SlideChangeDetector();
    const first = signature(textSlide([200, 100, 115, 140]));
    const second = signature(textSlide([150, 95, 100, 105]));
    expect(offerAll(detector, [first, first, second, second])).toEqual([null, "new", null, "new"]);
  });

  it("keeps a new slide when only the title changed (#222)", () => {
    const detector = new SlideChangeDetector();
    const first = signature(textSlide([200, 100, 115, 140]));
    const second = signature(textSlide([260, 100, 115, 140]));
    expect(offerAll(detector, [first, first, second, second])).toEqual([null, "new", null, "new"]);
  });

  it("does nothing when only the pointer moved", () => {
    const detector = new SlideChangeDetector();
    const words = [200, 100, 115, 140];
    const decisions = offerAll(detector, [
      signature(textSlide(words, { x: 300, y: 200 })),
      signature(textSlide(words, { x: 300, y: 200 })),
      signature(textSlide(words, { x: 420, y: 240 })),
      signature(textSlide(words, { x: 420, y: 240 })),
    ]);
    expect(decisions).toEqual([null, "new", null, null]);
  });

  it("keeps the first frame once it holds still, then each new slide once it settled", () => {
    const detector = new SlideChangeDetector();
    const first = signature(sharedWindow());
    const changed = sharedWindow();
    paint(changed, { left: 60, top: 80, right: 380, bottom: 248 }, [250, 230, 200]);
    paint(changed, { left: 90, top: 100, right: 300, bottom: 120 }, [120, 20, 20]);
    const second = signature(changed);
    expect(offerAll(detector, [first, first, first, second, second, second])).toEqual([
      null,
      "new",
      null,
      null,
      "new",
      null,
    ]);
  });

  it("keeps nothing while the frame is still moving", () => {
    const detector = new SlideChangeDetector();
    const levels = [0, 60, 120, 180, 240];
    const decisions = offerAll(
      detector,
      levels.map((level) => signature(frame(64, 36, level))),
    );
    expect(decisions.every((decision) => decision === null)).toBe(true);
  });

  it("keeps the slide once while a laser dot wanders over it (#222)", () => {
    const detector = new SlideChangeDetector();
    const words = [200, 100, 115, 140];
    const withDot = (x: number, y: number) => {
      const image = textSlide(words);
      paint(image, { left: x, top: y, right: x + 14, bottom: y + 14 }, [230, 30, 30]);
      return signature(image);
    };
    const spots = [[150, 90], [150, 90], [300, 140], [300, 140], [420, 200], [420, 200], [200, 260], [200, 260]];
    const decisions = offerAll(detector, spots.map(([x, y]) => withDot(x ?? 0, y ?? 0)));
    expect(decisions.filter((decision) => decision !== null)).toEqual(["new"]);
  });

  it("keeps a slide with a looping animation once (#222)", () => {
    const detector = new SlideChangeDetector();
    const frames = [0, 1, 2].map((phase) =>
      signature(
        slideWithPicture((image) =>
          paint(image, { left: 360 + phase * 50, top: 130, right: 410 + phase * 50, bottom: 280 }, [40, 120, 200]),
        ),
      ),
    );
    const decisions = offerAll(
      detector,
      Array.from({ length: 12 }, (_, sample) => frames[sample % 3] ?? frames[0]!),
    );
    expect(decisions.filter((decision) => decision !== null)).toEqual(["new"]);
  });

  it("keeps a full-screen video once while it plays, even where the title would be (#222)", () => {
    const detector = new SlideChangeDetector();
    const frames = [0, 1, 2, 3].map((phase) => {
      const image = textSlide([]);
      // The video fills the slide; a bright object moves across its top, where titles sit.
      paint(image, { left: 100, top: 60, right: 540, bottom: 296 }, [70, 90, 60]);
      paint(image, { left: 120 + phase * 90, top: 66, right: 200 + phase * 90, bottom: 100 }, [240, 240, 230]);
      return signature(image);
    });
    const decisions = offerAll(
      detector,
      Array.from({ length: 20 }, (_, sample) => frames[sample % 4] ?? frames[0]!),
    );
    expect(decisions.filter((decision) => decision !== null)).toEqual(["new"]);
  });

  it("updates the slide, instead of keeping a new one, when a video in it pauses on another frame (#222)", () => {
    const detector = new SlideChangeDetector();
    const pausedOn = (left: number, rgb: [number, number, number]) =>
      signature(slideWithPicture((image) => paint(image, { left, top: 150, right: left + 90, bottom: 260 }, rgb)));
    const first = pausedOn(370, [40, 120, 200]);
    const later = pausedOn(420, [200, 90, 40]);
    expect(offerAll(detector, [first, first, later, later, later])).toEqual([null, "new", null, "update", null]);
  });

  it("updates the slide for each new bullet line of a build, and keeps the next slide (#222)", () => {
    const detector = new SlideChangeDetector();
    const twoBullets = signature(textSlide([200, 100, 115]));
    const threeBullets = signature(textSlide([200, 100, 115, 140]));
    const otherSlide = signature(textSlide([150, 260, 90, 200]));
    expect(offerAll(detector, [twoBullets, twoBullets, threeBullets, threeBullets, otherSlide, otherSlide])).toEqual([
      null,
      "new",
      null,
      "update",
      null,
      "new",
    ]);
  });

  it("keeps a new slide with the same title when much of the slide changed (#222)", () => {
    const detector = new SlideChangeDetector();
    const first = signature(textSlide([200, 100, 115, 140]));
    const changed = textSlide([200]);
    paint(changed, { left: 110, top: 120, right: 530, bottom: 290 }, [60, 140, 90]);
    const second = signature(changed);
    expect(offerAll(detector, [first, first, second, second])).toEqual([null, "new", null, "new"]);
  });

  it("keeps a slide reached through a transition caught halfway", () => {
    const detector = new SlideChangeDetector();
    const first = textSlide([200, 100, 115, 140]);
    const second = textSlide([120, 220, 60, 180]);
    const halfway: RgbaImage = {
      width: first.width,
      height: first.height,
      data: first.data.map((value, index) => Math.round((value + (second.data[index] ?? 0)) / 2)),
    };
    const decisions = offerAll(detector, [first, first, halfway, second, second].map(signature));
    expect(decisions).toEqual([null, "new", null, null, "new"]);
  });

  it("does not keep a slide shown again soon after (#222)", () => {
    const detector = new SlideChangeDetector();
    const first = signature(textSlide([200, 100, 115, 140]));
    const second = signature(textSlide([150, 260, 90, 200]));
    expect(offerAll(detector, [first, first, second, second, first, first])).toEqual([
      null,
      "new",
      null,
      "new",
      null,
      null,
    ]);
  });

  it("ignores a signature of another size", () => {
    const detector = new SlideChangeDetector();
    const short = new Float32Array(32 * 18).fill(200);
    expect(offerAll(detector, [short, short])).toEqual([null, null]);
  });
});
