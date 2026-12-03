/**
 * Slide capture from a screen share (Issue #102): finding the slide inside a shared frame, and
 * deciding when the content changed and settled, so each slide is kept once.
 *
 * Works on plain RGBA buffers (`ImageData`'s layout), so it runs in the content script and in
 * tests alike. A shared window often shows the slide letterboxed inside the presenting app: the
 * slide is the largest rectangle with strong edges on all four sides, a slide-like aspect ratio
 * (1.2–2.0), and an even colour just outside. Edges compare each colour channel, so a coloured
 * slide edge on a dark background counts even when its brightness barely changes. When no such
 * rectangle exists (a full-screen slide show), the whole frame is the slide.
 */

/** An RGBA image. */
export interface RgbaImage {
  width: number;
  height: number;
  data: Uint8ClampedArray;
}

/** A rectangle in pixels; `right` and `bottom` are exclusive. */
export interface Box {
  left: number;
  top: number;
  right: number;
  bottom: number;
}

/** A step this large in any channel is an edge. */
const EDGE_STEP = 40;
/** A row or column is an edge line when this share of it is edge. */
const LINE_SHARE = 0.25;
/** Each side of the slide must be edge along this share of its length. */
const SIDE_SHARE = 0.8;
/** The band outside the slide checked for an even colour. */
const BAND = 8;
/** The largest brightness standard deviation of that band. */
const BAND_DEVIATION = 6;

/** The largest channel step between two pixels. */
function step(data: Uint8ClampedArray, first: number, second: number): number {
  return Math.max(
    Math.abs((data[first] ?? 0) - (data[second] ?? 0)),
    Math.abs((data[first + 1] ?? 0) - (data[second + 1] ?? 0)),
    Math.abs((data[first + 2] ?? 0) - (data[second + 2] ?? 0)),
  );
}

/**
 * Finds the slide inside a shared frame.
 *
 * Inputs: The frame. Outputs: The slide's box, or `null` when the frame shows no letterboxed
 * slide (keep the whole frame). Side effects: None.
 */
export function findSlideBox(image: RgbaImage): Box | null {
  const { width, height, data } = image;
  // horizontal[y][x]: edge between rows y and y+1; vertical[y][x]: between columns x and x+1.
  const horizontal = new Uint8Array((height - 1) * width);
  const vertical = new Uint8Array(height * (width - 1));
  for (let y = 0; y < height; y += 1) {
    for (let x = 0; x < width; x += 1) {
      const here = (y * width + x) * 4;
      if (y + 1 < height && step(data, here, here + width * 4) > EDGE_STEP) {
        horizontal[y * width + x] = 1;
      }
      if (x + 1 < width && step(data, here, here + 4) > EDGE_STEP) {
        vertical[y * (width - 1) + x] = 1;
      }
    }
  }
  const rowShare = (y: number, from: number, to: number) => {
    let sum = 0;
    for (let x = from; x < to; x += 1) sum += horizontal[y * width + x] ?? 0;
    return sum / Math.max(1, to - from);
  };
  const columnShare = (x: number, from: number, to: number) => {
    let sum = 0;
    for (let y = from; y < to; y += 1) sum += vertical[y * (width - 1) + x] ?? 0;
    return sum / Math.max(1, to - from);
  };
  const rows: number[] = [];
  for (let y = 0; y < height - 1; y += 1) if (rowShare(y, 0, width) > LINE_SHARE) rows.push(y);
  const columns: number[] = [];
  for (let x = 0; x < width - 1; x += 1) if (columnShare(x, 0, height) > LINE_SHARE) columns.push(x);

  let best: { area: number; box: Box } | null = null;
  for (const [topIndex, top] of rows.entries()) {
    for (const bottom of rows.slice(topIndex + 1)) {
      if (bottom - top < 0.2 * height) continue;
      for (const [leftIndex, left] of columns.entries()) {
        for (const right of columns.slice(leftIndex + 1)) {
          if (right - left < 0.2 * width) continue;
          const ratio = (right - left) / (bottom - top);
          if (ratio < 1.2 || ratio > 2.0) continue;
          const sides = [
            rowShare(top, left, right),
            rowShare(bottom, left, right),
            columnShare(left, top, bottom),
            columnShare(right, top, bottom),
          ];
          if (Math.min(...sides) < SIDE_SHARE) continue;
          if (!evenBand(image, top, bottom, left, right)) continue;
          const area = (right - left) * (bottom - top);
          if (!best || area > best.area) {
            best = { area, box: { left: left + 1, top: top + 1, right: right + 1, bottom: bottom + 1 } };
          }
        }
      }
    }
  }
  if (!best) return null;
  const { box } = best;
  const coversFrame =
    box.right - box.left >= width - 2 * BAND && box.bottom - box.top >= height - 2 * BAND;
  return coversFrame ? null : box;
}

/** Whether the band just outside the edge lines has one even brightness. */
function evenBand(image: RgbaImage, top: number, bottom: number, left: number, right: number): boolean {
  const { width, height, data } = image;
  const values: number[] = [];
  const add = (x: number, y: number) => {
    const index = (y * width + x) * 4;
    values.push(((data[index] ?? 0) + (data[index + 1] ?? 0) + (data[index + 2] ?? 0)) / 3);
  };
  for (let y = Math.max(top - BAND + 1, 0); y <= top; y += 1) for (let x = left + 1; x <= right; x += 1) add(x, y);
  for (let y = bottom + 1; y < Math.min(bottom + 1 + BAND, height); y += 1) for (let x = left + 1; x <= right; x += 1) add(x, y);
  for (let y = top + 1; y <= bottom; y += 1) {
    for (let x = Math.max(left - BAND + 1, 0); x <= left; x += 1) add(x, y);
    for (let x = right + 1; x < Math.min(right + 1 + BAND, width); x += 1) add(x, y);
  }
  if (values.length === 0) return false;
  const mean = values.reduce((sum, value) => sum + value, 0) / values.length;
  const variance = values.reduce((sum, value) => sum + (value - mean) ** 2, 0) / values.length;
  return Math.sqrt(variance) <= BAND_DEVIATION;
}

/**
 * Columns and rows of a frame signature: fine enough that a changed line of slide text moves
 * several cells (one cell is about 20 pixels of a 1280-pixel share).
 */
const SIGNATURE_WIDTH = 64;
const SIGNATURE_HEIGHT = 36;

/**
 * A small greyscale summary of a frame (64×36 cell averages), cheap to compare.
 *
 * Inputs: The frame. Outputs: The cell brightnesses. Side effects: None.
 */
export function signatureOf(image: RgbaImage): Float32Array {
  const signature = new Float32Array(SIGNATURE_WIDTH * SIGNATURE_HEIGHT);
  const counts = new Uint32Array(signature.length);
  const { width, height, data } = image;
  const stride = Math.max(1, Math.floor(Math.min(width / SIGNATURE_WIDTH, height / SIGNATURE_HEIGHT) / 4));
  for (let y = 0; y < height; y += stride) {
    const cellY = Math.min(SIGNATURE_HEIGHT - 1, Math.floor((y / height) * SIGNATURE_HEIGHT));
    for (let x = 0; x < width; x += stride) {
      const cellX = Math.min(SIGNATURE_WIDTH - 1, Math.floor((x / width) * SIGNATURE_WIDTH));
      const index = (y * width + x) * 4;
      const cell = cellY * SIGNATURE_WIDTH + cellX;
      signature[cell] = (signature[cell] ?? 0) + ((data[index] ?? 0) + (data[index + 1] ?? 0) + (data[index + 2] ?? 0)) / 3;
      counts[cell] = (counts[cell] ?? 0) + 1;
    }
  }
  return signature.map((sum, cell) => sum / Math.max(1, counts[cell] ?? 1));
}

/** Columns and rows of the title band: fine enough to see a changed word of a slide's title. */
const TITLE_BAND_WIDTH = 160;
const TITLE_BAND_HEIGHT = 10;
/** The title band covers this top share of the slide, where slide titles sit (#222). */
const TITLE_BAND_SHARE = 0.22;
/** Cells of the coarse grid at the start of a slide signature. */
const GRID_CELLS = SIGNATURE_WIDTH * SIGNATURE_HEIGHT;
/** Length of a `slideSignatureOf` signature: the coarse grid, then the title band. */
export const SLIDE_SIGNATURE_LENGTH = GRID_CELLS + TITLE_BAND_WIDTH * TITLE_BAND_HEIGHT;

/**
 * Mean greyscale brightness of `columns` × `rows` cells over `region` of `image`, sampling a few
 * pixels per cell side.
 *
 * Inputs: The image, a region inside it, the cell counts. Outputs: The cell means, row by row.
 * Side effects: None.
 */
function cellMeans(image: RgbaImage, region: Box, columns: number, rows: number): Float32Array {
  const sums = new Float32Array(columns * rows);
  const counts = new Uint32Array(sums.length);
  const { width, data } = image;
  const regionWidth = Math.max(1, region.right - region.left);
  const regionHeight = Math.max(1, region.bottom - region.top);
  const stride = Math.max(1, Math.floor(Math.min(regionWidth / columns, regionHeight / rows) / 3));
  for (let y = region.top; y < region.bottom; y += stride) {
    const cellY = Math.min(rows - 1, Math.floor(((y - region.top) / regionHeight) * rows));
    for (let x = region.left; x < region.right; x += stride) {
      const cellX = Math.min(columns - 1, Math.floor(((x - region.left) / regionWidth) * columns));
      const index = (y * width + x) * 4;
      const cell = cellY * columns + cellX;
      sums[cell] = (sums[cell] ?? 0) + ((data[index] ?? 0) + (data[index + 1] ?? 0) + (data[index + 2] ?? 0)) / 3;
      counts[cell] = (counts[cell] ?? 0) + 1;
    }
  }
  return sums.map((sum, cell) => sum / Math.max(1, counts[cell] ?? 1));
}

/**
 * The signature `SlideChangeDetector` compares (#222): the slide's 64×36 coarse grid, followed by
 * a finer 160×10 band over its top `TITLE_BAND_SHARE`, where the title sits. Read inside the
 * slide, so the presenting app around a letterboxed slide (toolbars, clocks) does not count.
 *
 * Inputs: The frame and the slide's box in it (`findSlideBox`; `null` for the whole frame).
 * Outputs: `SLIDE_SIGNATURE_LENGTH` cell brightnesses. Side effects: None.
 */
export function slideSignatureOf(image: RgbaImage, box: Box | null): Float32Array {
  const slide = box ?? { left: 0, top: 0, right: image.width, bottom: image.height };
  const titleBottom = slide.top + Math.max(1, Math.round((slide.bottom - slide.top) * TITLE_BAND_SHARE));
  const signature = new Float32Array(SLIDE_SIGNATURE_LENGTH);
  signature.set(cellMeans(image, slide, SIGNATURE_WIDTH, SIGNATURE_HEIGHT), 0);
  signature.set(cellMeans(image, { ...slide, bottom: titleBottom }, TITLE_BAND_WIDTH, TITLE_BAND_HEIGHT), GRID_CELLS);
  return signature;
}

/**
 * A cell changed when its brightness moved by more than this (video compression noise stays near
 * 2; a line of text appearing or disappearing moves a cell by 15 to 90 in the #102 live test).
 */
const CHANGED_CELL_STEP = 12;
/**
 * Content differs when at least this many cells changed, not counting specks (`SPECK_SPAN`) and
 * moving areas. Slides sharing a layout differed in about 47 in the #102 live test. A mean over
 * the whole frame missed them: text is a small share of a slide.
 */
const CHANGED_CELLS = 8;
/**
 * A group of touching changed cells at most this many columns wide and rows high is a speck, not
 * content: the mouse pointer or a presenter's laser dot covers one to three cells each way
 * (#222), while a line of text is wider.
 */
const SPECK_SPAN = 3;
/**
 * A cell changed this many times while one slide is shown is a moving area, such as an
 * animation or a video in the slide (#222), and is left out of comparisons. Three, so that a
 * transition caught halfway (two changes) still counts as a new slide.
 */
const MOVING_CHANGES = 3;
/** A change between samples of at least this share of the grid is a different picture. */
const NEW_SLIDE_SHARE = 0.25;
/**
 * A still frame whose title band matches the shown slide's and whose grid differs in less than
 * this share is the same slide that changed: a build adding a line, a video in it paused on
 * another frame. On the #222 meeting such changes covered at most 9% of the grid, while two
 * slides sharing a title (the same heading, another chart) differed in 17% or more.
 */
const SAME_SLIDE_SHARE = 0.12;
/**
 * A title-band cell changed when its brightness moved by more than this: band cells are small,
 * so one changed letter moves them a lot, while compression noise stays far below.
 */
const TITLE_CELL_STEP = 24;
/**
 * A group of changed title-band cells at most this many columns wide is a speck (a laser dot or
 * the pointer over the title), not a changed word: a word of a title spans more (#222).
 */
const TITLE_SPECK_COLUMNS = 6;
/**
 * The title changed when at least this many title-band cells changed, specks aside. Different
 * titles changed 24 or more cells in the #222 tests; frames of one slide changed at most 3.
 */
const TITLE_CHANGED_CELLS = 10;
/** A frame like one of this many recently kept slides is not kept again (#222). */
const RECENT_SLIDES = 5;

/**
 * The cells that changed by more than `step` between two grids, grouped with their eight
 * neighbours, keeping only the groups `isContent` accepts.
 *
 * Inputs: Two grids of the same size, `columns` wide, the step, and a test of a group's column
 * and row span. Outputs: One flag per cell. Side effects: None.
 */
function changedGroups(
  first: Float32Array,
  second: Float32Array,
  columns: number,
  step: number,
  isContent: (columnSpan: number, rowSpan: number) => boolean,
): Uint8Array {
  const rows = Math.floor(first.length / columns);
  const changed = new Uint8Array(first.length);
  for (let index = 0; index < first.length; index += 1) {
    if (Math.abs((first[index] ?? 0) - (second[index] ?? 0)) > step) changed[index] = 1;
  }
  const content = new Uint8Array(first.length);
  const seen = new Uint8Array(first.length);
  for (let start = 0; start < changed.length; start += 1) {
    if (!changed[start] || seen[start]) continue;
    const group: number[] = [];
    const stack = [start];
    seen[start] = 1;
    let leftmost = columns;
    let rightmost = 0;
    let topmost = rows;
    let bottommost = 0;
    while (stack.length > 0) {
      const cell = stack.pop() ?? 0;
      group.push(cell);
      const x = cell % columns;
      const y = Math.floor(cell / columns);
      leftmost = Math.min(leftmost, x);
      rightmost = Math.max(rightmost, x);
      topmost = Math.min(topmost, y);
      bottommost = Math.max(bottommost, y);
      for (let dy = -1; dy <= 1; dy += 1) {
        for (let dx = -1; dx <= 1; dx += 1) {
          const nx = x + dx;
          const ny = y + dy;
          if (nx < 0 || ny < 0 || nx >= columns || ny >= rows) continue;
          const neighbour = ny * columns + nx;
          if (changed[neighbour] && !seen[neighbour]) {
            seen[neighbour] = 1;
            stack.push(neighbour);
          }
        }
      }
    }
    if (isContent(rightmost - leftmost + 1, bottommost - topmost + 1)) for (const cell of group) content[cell] = 1;
  }
  return content;
}

/** The coarse-grid cells that changed between two slide signatures, without specks. */
function changedContent(first: Float32Array, second: Float32Array): Uint8Array {
  return changedGroups(
    first.subarray(0, GRID_CELLS),
    second.subarray(0, GRID_CELLS),
    SIGNATURE_WIDTH,
    CHANGED_CELL_STEP,
    (columnSpan, rowSpan) => columnSpan > SPECK_SPAN || rowSpan > SPECK_SPAN,
  );
}

/**
 * The title-band cells that changed between two slide signatures, without specks.
 *
 * Inputs: Two slide signatures. Outputs: One flag per title-band cell. Side effects: None.
 */
function changedTitle(first: Float32Array, second: Float32Array): Uint8Array {
  return changedGroups(
    first.subarray(GRID_CELLS),
    second.subarray(GRID_CELLS),
    TITLE_BAND_WIDTH,
    TITLE_CELL_STEP,
    (columnSpan) => columnSpan > TITLE_SPECK_COLUMNS,
  );
}

/** The coarse-grid cell under each title-band cell, to leave out the band's moving areas. */
const GRID_CELL_UNDER_TITLE = Uint16Array.from({ length: TITLE_BAND_WIDTH * TITLE_BAND_HEIGHT }, (_, cell) => {
  const column = Math.floor(((cell % TITLE_BAND_WIDTH) * SIGNATURE_WIDTH) / TITLE_BAND_WIDTH);
  const bandRow = Math.floor(cell / TITLE_BAND_WIDTH);
  const row = Math.floor(((bandRow + 0.5) / TITLE_BAND_HEIGHT) * TITLE_BAND_SHARE * SIGNATURE_HEIGHT);
  return row * SIGNATURE_WIDTH + column;
});

/**
 * What `SlideChangeDetector.offer` decided about a frame: `"new"` when a new slide settled (keep
 * this frame), `"update"` when the shown slide settled with more or other content (a build, a
 * paused video: this frame replaces the slide's earlier picture), `null` for nothing to keep.
 */
export type SlideDecision = "new" | "update" | null;

/** A kept slide: its latest frame's signature, and whether it was shown again (#222). */
interface KeptSlide {
  signature: Float32Array;
  /** Shown again after another slide: its picture was already sent, so it is not updated. */
  shownAgain: boolean;
}

/**
 * Decides which frames of a share to keep: one per slide, once it settled, updated while the
 * slide grows, and not again when a recent slide is shown again. A laser dot or pointer, areas
 * of the slide that keep moving (animations, videos), and changes that leave the title and most
 * of the slide alone are not new slides (#222).
 */
export class SlideChangeDetector {
  /** The recently kept slides, newest last. */
  private kept: KeptSlide[] = [];
  /** The slide on screen, one of `kept`. */
  private shown: KeptSlide | null = null;
  private previous: Float32Array | null = null;
  /** How many times each grid cell changed while the shown slide is on screen. */
  private changeCounts = new Uint8Array(GRID_CELLS);

  /**
   * Offers the latest frame's signature.
   *
   * Inputs: Its `slideSignatureOf` (sample about once a second; another length is ignored).
   * Outputs: What to do with this frame (`SlideDecision`). Side effects: Updates the detector.
   */
  offer(signature: Float32Array): SlideDecision {
    if (signature.length !== SLIDE_SIGNATURE_LENGTH) {
      this.previous = null;
      return null;
    }
    const previous = this.previous;
    this.previous = signature;
    if (!previous) return null;
    const moved = changedContent(previous, signature);
    if (moved.reduce((sum, flag) => sum + flag, 0) >= NEW_SLIDE_SHARE * GRID_CELLS) {
      this.changeCounts.fill(0);
      return null;
    }
    for (let cell = 0; cell < moved.length; cell += 1) {
      if (moved[cell]) this.changeCounts[cell] = Math.min(255, (this.changeCounts[cell] ?? 0) + 1);
    }
    if (this.outsideMoving(moved) >= CHANGED_CELLS) return null;

    const shown = this.shown;
    if (shown) {
      const relation = this.relation(shown.signature, signature);
      if (relation === "same") return null;
      if (relation === "changed") {
        shown.signature = signature;
        return shown.shownAgain ? null : "update";
      }
    }
    this.changeCounts.fill(0);
    const recent = this.kept.find((slide) => slide !== shown && this.relation(slide.signature, signature) !== "other");
    if (recent) {
      recent.signature = signature;
      recent.shownAgain = true;
      this.shown = recent;
      return null;
    }
    const slide: KeptSlide = { signature, shownAgain: false };
    this.kept.push(slide);
    if (this.kept.length > RECENT_SLIDES) this.kept.shift();
    this.shown = slide;
    return "new";
  }

  /**
   * How a settled frame relates to a kept slide: `"same"` when nothing but specks and moving
   * areas changed, `"changed"` when the title stayed and less than `SAME_SLIDE_SHARE` of the
   * grid changed, otherwise `"other"`.
   */
  private relation(kept: Float32Array, signature: Float32Array): "same" | "changed" | "other" {
    if (this.titleChanged(kept, signature)) return "other";
    const changed = this.outsideMoving(changedContent(kept, signature));
    if (changed < CHANGED_CELLS) return "same";
    return changed < SAME_SLIDE_SHARE * GRID_CELLS ? "changed" : "other";
  }

  /**
   * Whether the title differs, specks and moving areas aside (a full-screen video moves where a
   * title would sit).
   */
  private titleChanged(kept: Float32Array, signature: Float32Array): boolean {
    const changed = changedTitle(kept, signature);
    let count = 0;
    for (let cell = 0; cell < changed.length; cell += 1) {
      if (changed[cell] && !this.isMoving(GRID_CELL_UNDER_TITLE[cell] ?? 0)) count += 1;
    }
    return count >= TITLE_CHANGED_CELLS;
  }

  /** Whether a grid cell is a moving area of the shown slide. */
  private isMoving(cell: number): boolean {
    return (this.changeCounts[cell] ?? 0) >= MOVING_CHANGES;
  }

  /** How many flagged cells lie outside the moving areas of the shown slide. */
  private outsideMoving(cells: Uint8Array): number {
    let count = 0;
    for (let cell = 0; cell < cells.length; cell += 1) {
      if (cells[cell] && !this.isMoving(cell)) count += 1;
    }
    return count;
  }

  /** Forgets the kept slides (a new share started). Side effects: Resets the detector. */
  reset(): void {
    this.kept = [];
    this.shown = null;
    this.previous = null;
    this.changeCounts.fill(0);
  }
}
